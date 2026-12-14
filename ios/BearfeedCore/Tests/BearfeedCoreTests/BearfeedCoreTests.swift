import BearfeedCore
import Foundation
import Testing

private func date(_ id: String) -> SchoolDate { SchoolDate(id: id)! }
private let pacific = TimeZone(identifier: "America/Los_Angeles")!

private let december = """
    {"school":"Osborn","month":"2026-12","days":{
      "2026-12-18":{"title":"Pizza","sides":["Salad"],"alt":"Bagel","notes":["Half day"]},
      "2026-12-21":{"title":"Pasta","sides":[],"alt":"","notes":[]}
    }}
    """
private let scheduleFixture = """
    BEGIN:VCALENDAR
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20261218
    SUMMARY:Day 5
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20261221
    SUMMARY:Da
     y 6
    END:VEVENT
    BEGIN:VEVENT
    DTSTART;VALUE=DATE:20270104
    SUMMARY:Day 1
    END:VEVENT
    END:VCALENDAR
    """
private let scheduleData = Data(scheduleFixture.replacingOccurrences(of: "\n", with: "\r\n").utf8)
private let schoolCalendarFixture = """
    {"version":2,"categories":[
      {"id":"schedule-changes","name":"Schedule Changes","defaultVisible":true},
      {"id":"pto-family-events","name":"PTO & Family Events","defaultVisible":false},
      {"id":"new-category","name":"New Category","defaultVisible":true}
    ],"events":[
      {"id":"dismissal","title":"Early Dismissal – Parent Conferences, Grades K–5","categoryId":"schedule-changes","grades":["5"],
       "notice":"early-dismissal","startDate":"2026-12-23","endDateExclusive":"2026-12-24","startsAt":"2026-12-23T16:30:00.000Z"},
      {"id":"recess","title":"No School – Winter Recess","categoryId":"schedule-changes","grades":[],
       "notice":"closure","startDate":"2026-12-24","endDateExclusive":"2027-01-02"},
      {"id":"book-fair","title":"Book Fair","categoryId":"pto-family-events","grades":["2","4"],
       "startDate":"2026-12-19","endDateExclusive":"2026-12-21"},
      {"id":"assembly","title":"Assembly","categoryId":"new-category","grades":[],
       "startDate":"2026-12-21","endDateExclusive":"2026-12-22"},
      {"id":"concert","title":"Concert","categoryId":"new-category","grades":["2"],
       "startDate":"2027-01-15","endDateExclusive":"2027-01-16"}
    ]}
    """
private let schoolCalendarData = Data(schoolCalendarFixture.utf8)

private func content() throws -> CalendarContent {
    CalendarContent(menu: try LunchMenu.parse(Data(december.utf8)), schedule: try DaySchedule.parse(scheduleData))
}

@Test func feedDecodingAndMissingData() throws {
    let rolling = """
        {"school":"Osborn","months":[\(december),{"school":"Osborn","month":"2027-01","days":{}}]}
        """
    let menu = try LunchMenu.parse(Data(rolling.utf8))
    let schedule = try DaySchedule.parse(scheduleData)
    let calendar = CalendarContent(menu: menu, schedule: schedule)
    let settings = FamilySettings()
    let pizza = calendar.day(date("2026-12-18"), settings: settings)

    #expect(menu.publishedMonths == ["2026-12", "2027-01"])
    #expect(pizza.lunch.lunch?.title == "Pizza")
    #expect(pizza.lunch.lunch?.sides == ["Salad"])
    #expect(pizza.lunch.lunch?.alt == "Bagel")
    #expect(pizza.lunch.lunch?.notes == ["Half day"])
    #expect(pizza.schedule.day == .five)
    #expect(calendar.day(date("2026-12-19"), settings: settings).lunch == .notListed)
    #expect(calendar.day(date("2026-12-19"), settings: settings).schedule == .unscheduled)
    #expect(calendar.day(date("2027-02-01"), settings: settings).lunch == .unpublished)
    #expect(calendar.day(date("2027-02-01"), settings: settings).schedule == .unavailable)
    #expect(calendar.lastMonth(from: date("2026-12-18")) == date("2027-01-01"))
}

@Test func calendarSearchFindsMenuItemsAndSpecialsAcrossMonths() throws {
    let calendar = try content()
    var settings = FamilySettings()
    var child = ChildProfile()
    child.specials = [1: [.gym], 5: [.gym]]
    settings.children = [child, ChildProfile()]

    #expect(calendar.search(" \n ", settings: settings).isEmpty)
    #expect(calendar.search("  sÁLaD  ", settings: settings).first?.matches == ["Salad"])
    #expect(calendar.search("bagel", settings: settings).first?.date == date("2026-12-18"))
    #expect(calendar.search("day 6", settings: settings).first?.date == date("2026-12-21"))
    #expect(calendar.search("gym", settings: settings).map(\.date) == [date("2026-12-18"), date("2027-01-04")])
}

@Test func calendarSearchRespectsVisibilityAndGradesForEventDates() throws {
    let calendar = CalendarContent(schoolCalendar: try SchoolCalendar.parse(schoolCalendarData))
    var settings = FamilySettings()

    #expect(calendar.search("recess", settings: settings).map(\.date).contains(date("2027-01-01")))
    #expect(!calendar.search("recess", settings: settings).map(\.date).contains(date("2026-12-26")))
    #expect(calendar.search("book fair", settings: settings).isEmpty)

    settings.schoolCalendarVisibility["pto-family-events"] = true
    #expect(calendar.search("book fair", settings: settings).map(\.date) == [date("2026-12-19"), date("2026-12-20")])

    var child = ChildProfile()
    child.grade = .first
    settings.children = [child]
    #expect(calendar.search("book fair", settings: settings).isEmpty)
}

@Test func rejectsMalformedOrWrongSchoolFeeds() {
    #expect(throws: FeedError.self) {
        try LunchMenu.parse(Data(december.replacingOccurrences(of: "Osborn", with: "Other School").utf8))
    }
    #expect(throws: FeedError.self) {
        try LunchMenu.parse(Data(december.replacingOccurrences(of: "2026-12-21", with: "2027-01-21").utf8))
    }
    #expect(throws: FeedError.self) {
        try DaySchedule.parse(Data(scheduleFixture.replacingOccurrences(of: "Day 5", with: "Day 7").utf8))
    }
    #expect(throws: FeedError.self) {
        try DaySchedule.parse(Data("BEGIN:VCALENDAR\nEND:VCALENDAR".utf8))
    }
    #expect(throws: FeedError.invalidSchoolCalendar) {
        try SchoolCalendar.parse(Data(schoolCalendarFixture.replacingOccurrences(of: "2027-01-02", with: "2026-12-20").utf8))
    }
    let missingGrades = schoolCalendarFixture.replacingOccurrences(of: #","grades":[]"#, with: "")
    #expect(throws: DecodingError.self) {
        try SchoolCalendar.parse(Data(missingGrades.utf8))
    }
}

@Test func schoolCalendarUsesFeedCategoriesAndLocalPreferences() throws {
    let schoolCalendar = try SchoolCalendar.parse(schoolCalendarData)
    let calendar = CalendarContent(schoolCalendar: schoolCalendar)
    var settings = FamilySettings()
    let dismissal = try #require(calendar.day(date("2026-12-23"), settings: settings).notices.first)

    #expect(dismissal.notice == "early-dismissal")
    #expect(dismissal.title == "Early Dismissal – Parent Conferences, Grades K–5")
    #expect(dismissal.startTime == date("2026-12-23").time(hour: 11, minute: 30))
    #expect(calendar.day(date("2026-12-24"), settings: settings).isSchoolClosed)
    #expect(calendar.day(date("2026-12-26"), settings: settings).events.isEmpty)
    #expect(calendar.day(date("2027-01-02"), settings: settings).events.isEmpty)
    #expect(calendar.day(date("2026-12-19"), settings: settings).events.isEmpty)
    #expect(calendar.day(date("2026-12-21"), settings: settings).regularEvents.map(\.title) == ["Assembly"])
    #expect(calendar.lastMonth(from: date("2026-12-18")) == date("2027-01-01"))

    settings.schoolCalendarVisibility = ["schedule-changes": false, "pto-family-events": true, "new-category": false]
    #expect(calendar.day(date("2026-12-23"), settings: settings).events.isEmpty)
    #expect(calendar.day(date("2026-12-19"), settings: settings).regularEvents.map(\.title) == ["Book Fair"])
    #expect(calendar.day(date("2026-12-20"), settings: settings).regularEvents.map(\.title) == ["Book Fair"])
    #expect(calendar.day(date("2026-12-21"), settings: settings).events.isEmpty)
    #expect(calendar.lastMonth(from: date("2026-12-18"), settings: settings) == date("2026-12-01"))
    #expect(try JSONDecoder().decode(FamilySettings.self, from: JSONEncoder().encode(settings)) == settings)
}

@Test func schoolCalendarMatchesAnySelectedGrade() throws {
    let calendar = CalendarContent(schoolCalendar: try SchoolCalendar.parse(schoolCalendarData))
    let today = date("2026-12-18")
    let saturday = date("2026-12-19")
    let concert = date("2027-01-15")
    var settings = FamilySettings()
    settings.schoolCalendarVisibility = ["schedule-changes": false, "pto-family-events": true]
    settings.children = [ChildProfile(), ChildProfile()]

    #expect(calendar.schoolEvents(on: saturday, settings: settings).map(\.id) == ["book-fair"])
    #expect(calendar.lastMonth(from: today, settings: settings) == concert.firstOfMonth)

    settings.children[0].grade = .first
    #expect(calendar.schoolEvents(on: saturday, settings: settings).isEmpty)
    #expect(calendar.day(date("2026-12-21"), settings: settings).events.map(\.id) == ["assembly"])
    #expect(calendar.lastMonth(from: today, settings: settings) == today.firstOfMonth)

    settings.children[1].grade = .fourth
    #expect(calendar.day(saturday, settings: settings).events.map(\.id) == ["book-fair"])
    #expect(calendar.schoolEvents(on: concert, settings: settings).isEmpty)

    settings.children[0].grade = .second
    #expect(calendar.schoolEvents(on: concert, settings: settings).map(\.id) == ["concert"])
    #expect(calendar.lastMonth(from: today, settings: settings) == concert.firstOfMonth)

    settings.schoolCalendarVisibility = ["schedule-changes": true, "pto-family-events": false]
    #expect(calendar.schoolEvents(on: saturday, settings: settings).isEmpty)
    #expect(calendar.day(date("2026-12-23"), settings: settings).notices.map(\.id) == ["dismissal"])
    #expect(try JSONDecoder().decode(FamilySettings.self, from: JSONEncoder().encode(settings)) == settings)
}

@Test func perChildSpecialsFollowCycleDay() throws {
    var sam = ChildProfile()
    sam.name = "Sam"
    sam.specials = [5: [.gym, .art], 6: [.library]]
    var alex = ChildProfile()
    alex.name = "Alex"
    alex.specials = [5: [.music, .gym]]
    var settings = FamilySettings()
    settings.children = [sam, alex]

    let calendar = try content()
    let friday = calendar.day(date("2026-12-18"), settings: settings)
    #expect(friday.specials.map(\.activityNames) == ["Gym, Art", "Music, Gym"])
    #expect(friday.widgetSpecial == .art)
    #expect(!friday.showsSpecialsFirst)

    settings.dayDisplayPriority = .specials
    let morning = friday.date.time(hour: 8, minute: 0, in: pacific)
    let widgetDay = calendar.widgetDay(at: morning, settings: settings, in: pacific).day
    #expect(widgetDay.showsSpecialsFirst)
    #expect(widgetDay.specials.map(\.name) == ["Sam", "Alex"])
    #expect(widgetDay.lunch == friday.lunch)

    let monday = calendar.day(date("2026-12-21"), settings: settings)
    #expect(monday.specials.map(\.id) == [sam.id])
    #expect(monday.showsChildNames)
    #expect(monday.showsSpecialsFirst)
    #expect(monday.widgetSpecial == .library)
    #expect(calendar.day(date("2027-01-04"), settings: settings).widgetSpecial == nil)
    #expect(!calendar.day(date("2027-01-04"), settings: settings).showsSpecialsFirst)
    #expect(calendar.day(date("2026-12-19"), settings: settings).specials.isEmpty)

    settings.children = [sam]
    let singleChildMonday = calendar.day(date("2026-12-21"), settings: settings)
    #expect(singleChildMonday.specials.map(\.activityNames) == ["Library"])
    #expect(!singleChildMonday.showsChildNames)
}

@Test func perChildFavoriteMealsMatchEntreesAndAlternatives() throws {
    var sam = ChildProfile()
    sam.name = "Sam"
    sam.favoriteMeals = [" PIZZA ", "pásta", "pizza"]
    var alex = ChildProfile()
    alex.name = "Alex"
    alex.favoriteMeals = ["bage", "  "]
    var jordan = ChildProfile()
    jordan.name = "Jordan"
    jordan.favoriteMeals = ["Salad", "Half day", ""]
    var settings = FamilySettings()
    settings.children = [sam, alex, jordan]

    let calendar = try content()
    #expect(calendar.day(date("2026-12-18"), settings: settings).favoriteChildren == ["Sam", "Alex"])
    #expect(calendar.day(date("2026-12-21"), settings: settings).favoriteChildren == ["Sam"])
    #expect(calendar.day(date("2026-12-19"), settings: settings).favoriteChildren.isEmpty)
    #expect(calendar.day(date("2027-01-04"), settings: settings).favoriteChildren.isEmpty)
    #expect(try JSONDecoder().decode(FamilySettings.self, from: JSONEncoder().encode(settings)) == settings)
}

@Test func remindersUseThePreviousEveningAndCombineMatchingMeals() throws {
    var sam = ChildProfile()
    sam.favoriteMeals = ["Pizza", "Pasta"]
    var alex = ChildProfile()
    alex.favoriteMeals = ["Pizza", "Bagel"]
    var settings = FamilySettings()
    settings.children = [sam, alex]
    let calendar = try content()
    let thursday = date("2026-12-17")
    let sunday = date("2026-12-20")
    let monday = date("2026-12-21")
    let fridayReminder = thursday.time(hour: 19, minute: 0, in: pacific)

    #expect(calendar.upcomingFavoriteMealReminders(after: thursday.start, settings: settings, in: pacific).isEmpty)
    settings.favoriteMealReminders.enabled = true
    let planned = calendar.upcomingFavoriteMealReminders(after: thursday.start, settings: settings, in: pacific)
    #expect(planned.map(\.schoolDate) == [date("2026-12-18"), monday])
    #expect(planned.map(\.fireDate) == [fridayReminder, sunday.time(hour: 19, minute: 0, in: pacific)])
    #expect(planned.map(\.meals) == [["Pizza", "Bagel"], ["Pasta"]])
    #expect(calendar.upcomingFavoriteMealReminders(after: fridayReminder, settings: settings, in: pacific)
        .map(\.schoolDate) == [monday])

    settings.favoriteMealReminders.hour = 22
    settings.favoriteMealReminders.minute = 15
    let sundayNight = sunday.time(hour: 21, minute: 30, in: pacific)
    #expect(SchoolDate(sundayNight) == monday)
    let updated = calendar.upcomingFavoriteMealReminders(after: sundayNight, settings: settings, in: pacific)
    #expect(updated.map(\.fireDate) == [sunday.time(hour: 22, minute: 15, in: pacific)])
    #expect(try JSONDecoder().decode(FamilySettings.self, from: JSONEncoder().encode(settings)) == settings)
    settings.children.removeAll()
    #expect(calendar.upcomingFavoriteMealReminders(after: thursday.start, settings: settings, in: pacific).isEmpty)
}

@Test func reminderUsesTheLocalClockAcrossDaylightSavingChanges() throws {
    let march = """
        {"school":"Osborn","month":"2027-03","days":{
          "2027-03-13":{"title":"Pizza","sides":[],"alt":"","notes":[]},
          "2027-03-15":{"title":"Pizza","sides":[],"alt":"","notes":[]}
        }}
        """
    let calendar = CalendarContent(menu: try LunchMenu.parse(Data(march.utf8)))
    var child = ChildProfile()
    child.favoriteMeals = ["pizza"]
    var settings = FamilySettings()
    settings.children = [child]
    settings.favoriteMealReminders.enabled = true
    let planned = calendar.upcomingFavoriteMealReminders(after: date("2027-03-12").start, settings: settings, in: pacific)
    #expect(planned.map(\.schoolDate) == [date("2027-03-15")])
    let expectedTime = try #require(ISO8601DateFormatter().date(from: "2027-03-15T02:00:00Z"))
    #expect(planned.map(\.fireDate) == [expectedTime])
}

@Test func migratesExistingSpecialsAndPreservesCustomLabels() throws {
    let id = UUID()
    let previous = """
        {"children":[{"id":"\(id.uuidString)","name":"Sam",
          "specials":{"1":" gym ","2":"Spanish / Art","3":"Library & Makerspace","4":"  ","5":" library "}}],
          "rolloverEnabled":false,"cutoffHour":16,"cutoffMinute":15}
        """
    let decoder = JSONDecoder()
    let settings = try decoder.decode(FamilySettings.self, from: Data(previous.utf8))
    let child = try #require(settings.children.first)
    #expect(child.id == id)
    #expect(child.specials == [1: [.gym], 2: [.spanish, .art], 3: [.custom("Library & Makerspace")], 5: [.library]])
    #expect(!settings.rolloverEnabled)
    #expect(settings.dayDisplayPriority == .lunch)
    #expect(settings.cutoffHour == 16 && settings.cutoffMinute == 15)
    #expect(settings.favoriteMealReminders == FavoriteMealReminderSettings())
    let updated = try JSONEncoder().encode(settings)
    #expect(try decoder.decode(FamilySettings.self, from: updated) == settings)

    let priorSelections = """
        {"id":"\(id.uuidString)","name":"Sam","specials":{"1":["Art","Library"]}}
        """
    let existing = try decoder.decode(ChildProfile.self, from: Data(priorSelections.utf8))
    #expect(existing.specials == [1: [.art, .library]])
    #expect(existing.favoriteMeals.isEmpty)
}

@Test func nextSchoolDaySkipsWeekendsAndBreaks() throws {
    let calendar = try content()
    var settings = FamilySettings()
    let friday = date("2026-12-18")
    let saturday = date("2026-12-19")
    let monday = date("2026-12-21")
    let january = date("2027-01-04")

    #expect(calendar.widgetDay(at: friday.time(hour: 14, minute: 59, in: pacific), settings: settings, in: pacific).day.date == friday)
    #expect(calendar.widgetDay(at: settings.cutoff(on: friday, in: pacific), settings: settings, in: pacific).day.date == monday)
    #expect(calendar.widgetDay(at: saturday.start(in: pacific), settings: settings, in: pacific).day.date == monday)
    let next = calendar.widgetDay(at: settings.cutoff(on: monday, in: pacific), settings: settings, in: pacific)
    #expect(next.day.date == january)
    #expect(next.day.lunch == .unpublished)
    #expect(next.day.schedule.day == .one)
    #expect(calendar.widgetDay(at: date("2027-01-05").start(in: pacific), settings: settings, in: pacific).period == .noUpcomingDay)
    #expect(calendar.widgetDay(at: settings.cutoff(on: january, in: pacific), settings: settings, in: pacific).day.date == january)
    #expect(CalendarContent().widgetDay(at: friday.start(in: pacific), settings: settings, in: pacific).period == .noUpcomingDay)

    settings.cutoffHour = 22
    let fridayNight = friday.time(hour: 21, minute: 59, in: pacific)
    #expect(SchoolDate(fridayNight) == saturday)
    #expect(calendar.widgetDay(at: fridayNight, settings: settings, in: pacific).day.date == friday)
    let localCutoff = try #require(ISO8601DateFormatter().date(from: "2026-12-19T06:00:00Z"))
    #expect(settings.cutoff(on: friday, in: pacific) == localCutoff)
    #expect(calendar.widgetDay(at: localCutoff, settings: settings, in: pacific).day.date == monday)
    settings.rolloverEnabled = false
    #expect(calendar.widgetDay(at: saturday.start(in: pacific), settings: settings, in: pacific).day.date == saturday)
}

@Test func transitionsUseLocalCivilDates() throws {
    let calendar = try content()
    let friday = date("2026-12-18")
    let monday = date("2026-12-21")
    var settings = FamilySettings()
    var child = ChildProfile()
    child.name = "Sam"
    child.favoriteMeals = ["Pasta"]
    settings.children = [child]
    let timeline = calendar.widgetTransitions(from: friday.start(in: pacific), settings: settings, in: pacific)
    #expect(timeline.map(\.date) == [friday.start(in: pacific), settings.cutoff(on: friday, in: pacific),
                                     monday.start(in: pacific), settings.cutoff(on: monday, in: pacific)])
    #expect(timeline.map(\.content.period) == [.today, .nextSchoolDay, .today, .nextSchoolDay])
    #expect(timeline.map(\.content.day.favoriteChildren) == [[], ["Sam"], ["Sam"], []])

    let springForward = date("2027-03-14")
    let fallBack = date("2027-11-07")
    #expect(springForward.addingDays(1).start.timeIntervalSince(springForward.start) == 23 * 3600)
    #expect(fallBack.addingDays(1).start.timeIntervalSince(fallBack.start) == 25 * 3600)
    #expect(springForward.time(hour: 15, minute: 0).timeIntervalSince(springForward.start) == 14 * 3600)
    #expect(fallBack.time(hour: 15, minute: 0).timeIntervalSince(fallBack.start) == 16 * 3600)

    settings.rolloverEnabled = false
    let daily = calendar.widgetTransitions(from: springForward.start(in: pacific), settings: settings, days: 3, in: pacific)
    #expect(daily.map(\.date) == (0...2).map { springForward.addingDays($0).start(in: pacific) })
}

@Test func monthBoundariesAndWidgetLinks() {
    let leapDay = date("2028-02-29")
    #expect(leapDay.monthDates.count == 29)
    #expect(leapDay.monthDates.first?.id == "2028-02-01")
    #expect(leapDay.monthDates.last == leapDay)
    #expect(leapDay.addingMonths(1).id == "2028-03-01")
    #expect(SchoolDate(id: "2027-02-29") == nil)
    #expect(SchoolDate(widgetURL: leapDay.widgetURL) == leapDay)
    #expect(SchoolDate(widgetURL: URL(string: "bearfeed://settings/2028-02-29")!) == nil)
}

@Test func schoolWeeksSkipWeekendsAcrossMonths() {
    let friday = date("2027-01-29")
    let saturday = date("2027-01-30")
    let sunday = date("2027-01-31")
    let monday = date("2027-02-01")

    #expect(friday.weekdayOnOrAfter == friday)
    #expect(saturday.weekdayOnOrAfter == monday)
    #expect(sunday.weekdayOnOrAfter == monday)
    #expect(sunday.mondayOfWeek == date("2027-01-25"))
    #expect(monday.addingDays(1).mondayOfWeek == monday)
    #expect(saturday.monthDates.filter(\.isWeekday).last == friday)
    #expect(monday.monthDates.filter(\.isWeekday).first == monday)
}

@Test func cacheSurvivesIndependentFailuresAndSettingsPersist() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let versionOne = schoolCalendarFixture.replacingOccurrences(of: #""version":2"#, with: #""version":1"#)
    let legacyCalendar = """
        {"requestedAt":0,"value":\(versionOne)}
        """
    try Data(legacyCalendar.utf8).write(to: directory.appending(path: "school-events.json"))
    let online = FeedStore(directory: directory) { url in
        if url.lastPathComponent == "osborn-school-calendar.json" { return schoolCalendarData }
        if url.pathExtension == "ics" { return scheduleData }
        return Data(december.utf8)
    }
    #expect(online.cached().schoolCalendar == nil)
    let first = await online.refresh(maxAge: .infinity)
    #expect(!first.menuFailed && !first.scheduleFailed && !first.schoolCalendarFailed)
    #expect(first.content.schoolCalendar?.events.count == 5)
    #expect(online.cached() == first.content)

    let partiallyOnline = FeedStore(directory: directory) { url in
        if url.lastPathComponent == "osborn-day-schedule.ics" {
            return Data(scheduleFixture.replacingOccurrences(of: "Day 5", with: "Day 4").utf8)
        }
        return Data("<html>Temporarily unavailable</html>".utf8)
    }
    let second = await partiallyOnline.refresh(maxAge: 0)
    #expect(second.menuFailed && !second.scheduleFailed && second.schoolCalendarFailed)
    #expect(second.content.menu == first.content.menu)
    #expect(second.content.schoolCalendar == first.content.schoolCalendar)
    #expect(second.content.schedule?.days["2026-12-18"] == .four)

    let offline = FeedStore(directory: directory) { _ in throw URLError(.notConnectedToInternet) }
    let third = await offline.refresh(maxAge: 0)
    #expect(third.menuFailed && third.scheduleFailed && third.schoolCalendarFailed)
    #expect(third.content == second.content)
    let freshCache = await offline.refresh(maxAge: 300)
    #expect(!freshCache.menuFailed && !freshCache.scheduleFailed && !freshCache.schoolCalendarFailed)

    var family = FamilySettings()
    var child = ChildProfile()
    child.name = "Sam"
    child.specials[5] = [.music, .art]
    family.children = [child]
    family.dayDisplayPriority = .specials
    family.rolloverEnabled = false
    try online.save(settings: family)
    #expect(offline.settings() == family)
}
