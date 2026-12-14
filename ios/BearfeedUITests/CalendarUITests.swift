import UIKit
import XCTest

final class CalendarUITests: XCTestCase {
    @MainActor
    func testBottomSearchOpensMatchingDayAndReturnsToCalendar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launch()

        let day = app.buttons["school-day-2026-12-14"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        let usesSystemSearch = UIDevice.current.userInterfaceIdiom == .phone
        let search = usesSystemSearch ? app.searchFields.firstMatch : app.textFields["school-search-field"]
        XCTAssertTrue(search.isHittable)
        XCTAssertGreaterThan(search.frame.midY, app.frame.maxY - 120)
        let calendar = app.scrollViews["school-calendar"]
        calendar.swipeUp()
        XCTAssertTrue(search.isHittable)
        search.tap()
        if usesSystemSearch {
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(keyboard.frame.minY - search.frame.maxY, 0)
        }
        search.typeText("soupx")
        let empty = app.descendants(matching: .any)["school-search-empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        search.typeText(XCUIKeyboardKey.delete.rawValue)

        let result = app.buttons["school-search-result-2026-12-14"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(result.label.contains("Tomato Soup"))
        result.tap()
        let detail = app.scrollViews["school-day-details"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.staticTexts["Tomato Soup"].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))

        app.buttons[usesSystemSearch ? "close" : "Close search"].tap()
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
    }

    @MainActor
    func testRetryReportsFailureAndClearsItWhenSchoolCalendarRecovers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launchEnvironment["BEARFEED_TEST_CALENDAR_FAILURES"] = "2"
        app.launchEnvironment["BEARFEED_TEST_SCHOOL_NOTICES"] = "1"
        app.launch()

        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Couldn’t update the school calendar."].exists)

        retry.tap()
        let progress = app.descendants(matching: .any)["school-refresh-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Still couldn’t update the school calendar."].waitForExistence(timeout: 10))
        XCTAssertTrue(retry.exists)
        XCTAssertTrue(app.buttons["school-day-2026-12-14"].label.contains("Grilled Cheese"))

        retry.tap()
        let recoveredDay = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label CONTAINS %@", "school-day-2026-12-14", "Early Dismissal"
        )).firstMatch
        XCTAssertTrue(recoveredDay.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Still couldn’t update the school calendar."].exists)
        XCTAssertFalse(retry.exists)
    }

    @MainActor
    func testStatusBarTapReturnsToToday() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launch()

        let today = app.buttons["school-day-2026-12-14"]
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        let list = app.scrollViews["school-calendar"]
        let statusBar = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0))
            .withOffset(CGVector(dx: 0, dy: 30))

        list.swipeUp()
        XCTAssertFalse(today.isHittable)
        statusBar.tap()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))

        let first = app.descendants(matching: .any).matching(identifier: "school-day-2026-12-01").firstMatch
        for _ in 0..<5 where !first.isHittable { list.swipeDown() }
        XCTAssertTrue(first.isHittable)
        list.swipeDown()
        XCTAssertFalse(today.isHittable)
        statusBar.tap()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testSchoolCalendarNoticesAppearOnAffectedWeekdays() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launchEnvironment["BEARFEED_TEST_SCHOOL_NOTICES"] = "1"
        app.launch()

        let dismissal = app.buttons["school-day-2026-12-14"]
        XCTAssertTrue(dismissal.waitForExistence(timeout: 10))
        XCTAssertTrue(dismissal.label.contains("Early Dismissal – Parent Conferences"))
        XCTAssertTrue(dismissal.label.contains("11:30"))
        XCTAssertTrue(dismissal.label.contains("Grilled Cheese"))
        XCTAssertFalse(dismissal.label.contains("Guest Performance"))

        let closure = app.descendants(matching: .any).matching(identifier: "school-day-2026-12-16").firstMatch
        let list = app.scrollViews["school-calendar"]
        for _ in 0..<4 where !closure.isHittable { list.swipeUp() }
        XCTAssertTrue(closure.label.contains("No School – Winter Recess"))
        XCTAssertFalse(closure.label.contains("No lunch listed"))
        XCTAssertFalse(app.buttons["school-day-2026-12-16"].exists)

        app.buttons["Today"].tap()
        dismissal.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
                                                            "Early Dismissal – Parent Conferences")).firstMatch.exists)
        app.buttons["Close"].tap()

        app.buttons["Settings"].tap()
        app.buttons["School Calendar"].tap()
        let category = app.switches["school-category-school-events"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        XCTAssertEqual(category.value as? String, "0")
        app.buttons["school-category-events-school-events"].tap()
        XCTAssertTrue(app.navigationBars["School Events"].waitForExistence(timeout: 5))
        let events = app.descendants(matching: .any)
        let performance = events["school-category-event-performance"]
        XCTAssertTrue(performance.exists)
        XCTAssertTrue(performance.label.contains("Guest Performance"))
        XCTAssertTrue(performance.label.contains("Dec 14, 2026"))
        XCTAssertFalse(events["school-category-event-dismissal"].exists)
        app.navigationBars["School Events"].buttons.firstMatch.tap()

        app.buttons["school-category-events-schedule-changes"].tap()
        XCTAssertTrue(app.navigationBars["Schedule Changes"].waitForExistence(timeout: 5))
        let recess = events["school-category-event-break"]
        XCTAssertTrue(recess.exists)
        XCTAssertTrue(recess.label.contains("Dec 16, 2026"))
        XCTAssertTrue(recess.label.contains("Dec 17, 2026"))
        app.navigationBars["Schedule Changes"].buttons.firstMatch.tap()

        XCTAssertEqual(category.value as? String, "0")
        category.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(category.value as? String, "1")
        app.navigationBars["School Calendar"].buttons.firstMatch.tap()
        app.navigationBars["Settings"].buttons["Done"].tap()

        app.buttons["Today"].tap()
        XCTAssertTrue(dismissal.label.contains("School events"))
        XCTAssertTrue(dismissal.label.contains("Guest Performance"))
        XCTAssertTrue(dismissal.label.contains("Book Fair"))
        XCTAssertTrue(dismissal.label.contains("9:00"))
        XCTAssertTrue(dismissal.label.contains("+1 more"))
        XCTAssertFalse(dismissal.label.contains("Student Art Show"))
        dismissal.tap()
        let details = app.scrollViews["school-day-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        for _ in 0..<4 where !details.staticTexts["Osborn Hall"].isHittable { details.swipeUp() }
        XCTAssertTrue(details.staticTexts["Osborn Hall"].isHittable)
        for _ in 0..<4 where !details.staticTexts["Student Art Show"].isHittable { details.swipeUp() }
        XCTAssertTrue(details.staticTexts["Student Art Show"].isHittable)
        app.buttons["Close"].tap()

        let weekend = app.buttons["school-day-2026-12-19"]
        for _ in 0..<4 where !weekend.isHittable { list.swipeUp() }
        XCTAssertTrue(weekend.label.contains("Weekend Performance"))

        app.terminate()
        app.launch()
        XCTAssertTrue(dismissal.waitForExistence(timeout: 5))
        XCTAssertTrue(dismissal.label.contains("Guest Performance"))
    }

    @MainActor
    func testChildGradeFiltersEnabledSchoolEvents() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launchEnvironment["BEARFEED_TEST_SCHOOL_NOTICES"] = "1"
        app.launch()

        let today = app.buttons["school-day-2026-12-14"]
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.buttons["School Calendar"].tap()
        let category = app.switches["school-category-school-events"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(category.value as? String, "1")
        app.navigationBars["School Calendar"].buttons.firstMatch.tap()

        app.buttons["Add Child"].tap()
        let nickname = app.textFields["Nickname"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        nickname.tap()
        nickname.typeText("Sam")
        let grade = app.buttons["child-grade-picker"]
        grade.tap()
        app.buttons["Grade 1"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Sam"].waitForExistence(timeout: 5))
        app.navigationBars["Settings"].buttons["Done"].tap()

        XCTAssertFalse(today.label.contains("Guest Performance"))
        XCTAssertTrue(today.label.contains("Book Fair"))
        XCTAssertTrue(today.label.contains("Early Dismissal"))

        app.terminate()
        app.launch()
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertFalse(today.label.contains("Guest Performance"))

        app.buttons["Settings"].tap()
        app.buttons["Sam"].tap()
        grade.tap()
        app.buttons["Grade 4"].tap()
        app.buttons["Save"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()
        XCTAssertTrue(today.label.contains("Guest Performance"))
    }

    @MainActor
    func testSchoolHeaderRollsOverInForegroundAndStaysCompactOnWeekends() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14, hour: 14, minute: 59, second: 38)
        app.launch()

        let headers = app.descendants(matching: .any).matching(identifier: "school-header")
        let current = headers.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                   "Today", "Grilled Cheese")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        XCTAssertTrue(current.label.contains("Day 1"))
        let weekdayHeight = current.frame.height

        let next = headers.matching(NSPredicate(format: "label CONTAINS %@", "Next school day")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 25))
        XCTAssertTrue(next.label.contains("Tuesday"))
        XCTAssertTrue(next.label.contains("Day 6"))

        app.terminate()
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 12)
        app.launch()

        let weekend = headers.matching(NSPredicate(format: "label CONTAINS %@", "Osborn Elementary")).firstMatch
        XCTAssertTrue(weekend.waitForExistence(timeout: 10))
        XCTAssertTrue(weekend.label.contains("Saturday"))
        XCTAssertGreaterThan(weekdayHeight, weekend.frame.height + 40)
    }

    @MainActor
    func testFavoriteMealsAreSavedAndHighlightMatches() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launch()

        app.buttons["Settings"].tap()
        app.buttons["Add Child"].tap()
        let nickname = app.textFields["Nickname"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        nickname.tap()
        nickname.typeText("Sam")

        let favorite = app.textFields["Add a favorite meal"]
        let editor = app.collectionViews.firstMatch
        for _ in 0..<4 where !favorite.isHittable { editor.swipeUp() }
        favorite.tap()
        favorite.typeText("Pizza")
        app.buttons["Add Favorite"].tap()
        favorite.tap()
        favorite.typeText("Cheese")
        app.buttons["Save"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()

        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Grilled Cheese")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertEqual(meal.value as? String, "Favorite meal")
        XCTAssertFalse(meal.label.contains("Favorite for"))
        meal.tap()
        XCTAssertTrue(app.scrollViews["school-day-details"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Favorite for Sam"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertEqual(meal.value as? String, "Favorite meal")

        app.buttons["Settings"].tap()
        app.buttons["Sam"].tap()
        let pizza = app.staticTexts["Pizza"]
        let cheese = app.staticTexts["Cheese"]
        for _ in 0..<4 where !cheese.isHittable { editor.swipeUp() }
        XCTAssertTrue(pizza.isHittable)
        XCTAssertTrue(cheese.isHittable)
    }

    @MainActor
    func testSpecialsFirstShowsBothChildrenBeforeLunchAndPersists() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launch()

        app.buttons["Settings"].tap()
        addChild("Sam", specials: ["Art"], in: app)
        addChild("Alex", specials: ["Music"], in: app)
        let priority = app.descendants(matching: .any).matching(identifier: "day-display-priority").firstMatch
        let form = app.collectionViews.firstMatch
        for _ in 0..<3 where !priority.isHittable { form.swipeUp() }
        priority.tap()
        app.buttons["Specials"].tap()
        app.navigationBars["Settings"].buttons["Done"].tap()
        app.buttons["Today"].tap()

        let header = app.descendants(matching: .any).matching(identifier: "school-header").firstMatch
        let row = app.buttons["school-day-2026-12-14"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for label in [header.label, row.label] {
            let lunch = try XCTUnwrap(label.range(of: "Grilled Cheese"))
            let sam = try XCTUnwrap(label.range(of: "Sam"))
            let alex = try XCTUnwrap(label.range(of: "Alex"))
            XCTAssertTrue(label.contains("Art"))
            XCTAssertTrue(label.contains("Music"))
            XCTAssertLessThan(sam.lowerBound, lunch.lowerBound)
            XCTAssertLessThan(alex.lowerBound, lunch.lowerBound)
        }

        row.tap()
        let details = app.scrollViews["school-day-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertLessThan(details.staticTexts["Specials"].frame.minY, details.staticTexts["Grilled Cheese"].frame.minY)
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let label = row.label
        let alex = try XCTUnwrap(label.range(of: "Alex"))
        let lunch = try XCTUnwrap(label.range(of: "Grilled Cheese"))
        XCTAssertLessThan(alex.lowerBound, lunch.lowerBound)
    }

    @MainActor
    func testUnpublishedMonthsAreHiddenUntilExpanded() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launch()

        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Grilled Cheese")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 10))
        let unpublishedDay = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                               "Day 4", "Menu not published")).firstMatch
        let showMore = app.buttons["Show more months"]
        let showFewer = app.buttons["Show fewer months"]
        let list = app.scrollViews["school-calendar"]

        for _ in 0..<8 where !showMore.isHittable { list.swipeUp() }
        XCTAssertTrue(showMore.isHittable)
        XCTAssertFalse(unpublishedDay.exists)
        showMore.tap()
        for _ in 0..<8 where !unpublishedDay.isHittable { list.swipeUp() }
        XCTAssertTrue(unpublishedDay.isHittable)

        for _ in 0..<8 where !showFewer.isHittable { list.swipeUp() }
        XCTAssertTrue(showFewer.isHittable)
        showFewer.tap()
        XCTAssertFalse(unpublishedDay.exists)
    }

    @MainActor
    func testCalendarAndFamilySettings() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BEARFEED_TEST_FAMILY"] = UUID().uuidString
        app.launchEnvironment["BEARFEED_TEST_NOW"] = localDecemberTime(day: 14)
        app.launch()

        XCTAssertTrue(app.navigationBars["Bearfeed"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Month Grid"].exists)
        let meal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Grilled Cheese")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        app.scrollViews["school-calendar"].swipeUp()
        XCTAssertFalse(meal.isHittable)
        let weekDivider = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Week of ")).firstMatch
        XCTAssertTrue(weekDivider.exists)
        let weekends = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
                                                       "Saturday,", "Sunday,"))
        XCTAssertEqual(weekends.count, 0)
        app.buttons["Today"].tap()
        XCTAssertTrue(meal.isHittable)

        let noLunch = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                  "school-day-", "No lunch listed")
        XCTAssertEqual(app.buttons.matching(noLunch).count, 0)
        let scheduledWithoutLunch = NSPredicate(format: "label CONTAINS %@", "Day 6")
        let dayWithoutLunch = app.descendants(matching: .any).matching(noLunch)
            .matching(scheduledWithoutLunch).firstMatch
        XCTAssertTrue(dayWithoutLunch.isHittable)
        dayWithoutLunch.tap()
        let closeDetails = app.buttons["Close"]
        XCTAssertFalse(closeDetails.exists)
        meal.tap()
        XCTAssertTrue(closeDetails.waitForExistence(timeout: 5))
        let shortSheetCloseY = closeDetails.frame.midY
        closeDetails.tap()

        app.buttons["Settings"].tap()
        addChild("Sam", specials: ["Art", "Library"], in: app)
        app.navigationBars["Settings"].buttons["Done"].tap()
        app.buttons["Today"].tap()
        let header = app.descendants(matching: .any).matching(identifier: "school-header").firstMatch
        XCTAssertTrue(header.label.contains("Art, Library"))
        XCTAssertFalse(header.label.contains("Sam"))
        XCTAssertTrue(meal.label.contains("Art, Library"))
        XCTAssertFalse(meal.label.contains("Sam"))
        meal.tap()
        let details = app.scrollViews["school-day-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.staticTexts["Art, Library"].exists)
        XCTAssertFalse(details.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Sam")).firstMatch.exists)
        closeDetails.tap()

        app.buttons["Settings"].tap()
        addChild("Alex", specials: ["Music", "Spanish"], in: app)
        let rollover = app.switches["Show next school day"]
        XCTAssertTrue(rollover.exists)
        rollover.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(rollover.value as? String, "0")
        app.navigationBars["Settings"].buttons["Done"].tap()

        app.buttons["Today"].tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertTrue(header.label.contains("Sam · Art, Library"))
        XCTAssertTrue(header.label.contains("Alex · Music, Spanish"))
        XCTAssertTrue(meal.label.contains("Sam"))
        XCTAssertTrue(meal.label.contains("Alex"))
        XCTAssertTrue(meal.label.contains("Art, Library"))
        XCTAssertTrue(meal.label.contains("Music, Spanish"))
        meal.tap()
        XCTAssertTrue(closeDetails.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(closeDetails.frame.midY, app.frame.height * 0.4)
        XCTAssertLessThan(closeDetails.frame.midY, shortSheetCloseY - 40)
        XCTAssertTrue(details.staticTexts["Grilled Cheese"].exists)
        for value in ["Tomato Soup", "SunButter Sandwich", "Lunch is served early."] {
            XCTAssertTrue(details.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch.exists)
        }
        details.swipeUp()
        XCTAssertTrue(details.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Art, Library")).firstMatch.isHittable)
        XCTAssertTrue(details.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Music, Spanish")).firstMatch.isHittable)
        closeDetails.tap()
        XCTAssertTrue(meal.isHittable)

        app.terminate()
        app.launchEnvironment["BEARFEED_TEST_OFFLINE"] = "1"
        app.launch()
        app.buttons["Today"].tap()
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        app.buttons["Settings"].tap()
        XCTAssertEqual(app.switches["Show next school day"].value as? String, "0")
        XCTAssertTrue(app.buttons["Alex"].exists)
        app.buttons["Sam"].tap()
        XCTAssertEqual(app.textFields["Nickname"].value as? String, "Sam")
        let saved = app.buttons["specials-day-1"]
        XCTAssertTrue(saved.exists)
        XCTAssertTrue([saved.label, saved.value as? String ?? ""].joined().contains("Art, Library"))
    }

    private func localDecemberTime(day: Int, hour: Int = 12, minute: Int = 0, second: Int = 0) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second)
        return ISO8601DateFormatter().string(from: calendar.date(from: components)!)
    }

    @MainActor
    private func addChild(_ name: String, specials: [String], in app: XCUIApplication) {
        app.buttons["Add Child"].tap()
        let nickname = app.textFields["Nickname"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        nickname.tap()
        nickname.typeText(name)
        app.buttons["specials-day-1"].tap()
        for special in specials {
            let option = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", special)).firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)).tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5))
    }
}
