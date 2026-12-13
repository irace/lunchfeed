import BearfeedCore
import SwiftUI
import WidgetKit

@main
struct BearfeedApp: App {
    @UIApplicationDelegateAdaptor(BearfeedAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            CalendarScreen()
        }
    }
}

@MainActor @Observable
final class CalendarModel {
    static var now: Date {
        #if DEBUG
        return .now.addingTimeInterval(testClockOffset)
        #else
        return .now
        #endif
    }

    #if DEBUG
    private static let testClockOffset: TimeInterval = {
        guard let value = ProcessInfo.processInfo.environment["BEARFEED_TEST_NOW"],
              let date = ISO8601DateFormatter().date(from: value) else { return 0 }
        return date.timeIntervalSinceNow
    }()
    #endif

    private let store: FeedStore
    let favoriteMealNotifications = FavoriteMealNotifications()
    private(set) var content: CalendarContent
    private(set) var settings: FamilySettings
    private(set) var refreshing = false
    private(set) var lastRefreshWasRetry = false
    private(set) var menuFailed = false
    private(set) var scheduleFailed = false
    private(set) var schoolCalendarFailed = false

    init() {
        store = Self.makeStore()
        content = store.cached()
        settings = store.settings()
    }

    private static func makeStore() -> FeedStore {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["BEARFEED_TEST_FAMILY"], UUID(uuidString: id) != nil {
            let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: FeedStore.groupID)
            let directory = group?.appending(path: "UITests").appending(path: id)
            let today = SchoolDate(now, in: .current).weekdayOnOrAfter
            let dayWithoutLunch = today.addingDays(1).weekdayOnOrAfter
            let unpublishedDay = dayWithoutLunch.addingMonths(1).weekdayOnOrAfter
            let extraMonth = dayWithoutLunch.monthKey == today.monthKey
                ? "" : #",{"school":"Osborn","month":"\#(dayWithoutLunch.monthKey)","days":{}}"#
            let offline = ProcessInfo.processInfo.environment["BEARFEED_TEST_OFFLINE"] == "1"
            let failureCount = Int(ProcessInfo.processInfo.environment["BEARFEED_TEST_CALENDAR_FAILURES"] ?? "") ?? 0
            let calendarFailures = SchoolCalendarFixtureFailures(count: failureCount)
            let showNotices = ProcessInfo.processInfo.environment["BEARFEED_TEST_SCHOOL_NOTICES"] == "1"
            return FeedStore(directory: directory) { url in
                if offline { throw URLError(.notConnectedToInternet) }
                if url.lastPathComponent == "osborn-school-calendar.json" {
                    if await calendarFailures.consume() {
                        try await Task.sleep(for: .seconds(3))
                        throw URLError(.cannotConnectToHost)
                    }
                    return Self.schoolCalendarFixture(for: today, showNotices: showNotices)
                }
                if url.pathExtension == "ics" {
                    return Data("""
                        BEGIN:VCALENDAR
                        BEGIN:VEVENT
                        DTSTART;VALUE=DATE:\(today.id.replacingOccurrences(of: "-", with: ""))
                        SUMMARY:Day 1
                        END:VEVENT
                        BEGIN:VEVENT
                        DTSTART;VALUE=DATE:\(dayWithoutLunch.id.replacingOccurrences(of: "-", with: ""))
                        SUMMARY:Day 6
                        END:VEVENT
                        BEGIN:VEVENT
                        DTSTART;VALUE=DATE:\(unpublishedDay.id.replacingOccurrences(of: "-", with: ""))
                        SUMMARY:Day 4
                        END:VEVENT
                        END:VCALENDAR
                        """.utf8)
                }
                return Data("""
                    {"school":"Osborn","months":[{"school":"Osborn","month":"\(today.monthKey)",
                     "days":{"\(today.id)":{"title":"Grilled Cheese","alt":"SunButter Sandwich",
                     "sides":["Tomato Soup"],"notes":["Lunch is served early."]}}}\(extraMonth)]}
                    """.utf8)
            }
        }
        #endif
        return FeedStore()
    }

    #if DEBUG
    private nonisolated static func schoolCalendarFixture(for today: SchoolDate, showNotices: Bool) -> Data {
        let dayOff = today.addingDays(2).weekdayOnOrAfter
        let saturday = today.mondayOfWeek.addingDays(5)
        let notices = showNotices ? """
            {"id":"dismissal","title":"Early Dismissal – Parent Conferences","categoryId":"schedule-changes","grades":[],
             "notice":"early-dismissal","startDate":"\(today.id)","endDateExclusive":"\(today.addingDays(1).id)",
             "startsAt":"\(today.time(hour: 11, minute: 30).formatted(.iso8601))"},
            {"id":"break","title":"No School – Winter Recess","categoryId":"schedule-changes","grades":[],
             "notice":"closure","startDate":"\(dayOff.id)","endDateExclusive":"\(dayOff.addingDays(2).id)"},
            {"id":"performance","title":"Guest Performance","categoryId":"school-events","grades":["4"],
             "startDate":"\(today.id)","endDateExclusive":"\(today.addingDays(1).id)","location":"Osborn Hall"},
            {"id":"book-fair","title":"Book Fair","categoryId":"school-events","grades":[],
             "startDate":"\(today.id)","endDateExclusive":"\(today.addingDays(1).id)",
             "startsAt":"\(today.time(hour: 9, minute: 0).formatted(.iso8601))"},
            {"id":"art-show","title":"Student Art Show","categoryId":"school-events","grades":[],
             "startDate":"\(today.id)","endDateExclusive":"\(today.addingDays(1).id)"},
            {"id":"weekend","title":"Weekend Performance","categoryId":"school-events","grades":["4"],
             "startDate":"\(saturday.id)","endDateExclusive":"\(saturday.addingDays(1).id)"}
            """ : ""
        return Data("""
            {"version":2,"categories":[
              {"id":"schedule-changes","name":"Schedule Changes","defaultVisible":true},
              {"id":"school-events","name":"School Events","defaultVisible":false}
            ],"events":[\(notices)]}
            """.utf8)
    }
    #endif

    func refresh(force: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let previous = content
        let result = await store.refresh(previous: content, maxAge: force ? 0 : 15 * 60)
        guard !Task.isCancelled else { return }
        content = result.content
        lastRefreshWasRetry = force && (menuFailed || scheduleFailed || schoolCalendarFailed)
        menuFailed = result.menuFailed
        scheduleFailed = result.scheduleFailed
        schoolCalendarFailed = result.schoolCalendarFailed
        if previous != content { WidgetCenter.shared.reloadTimelines(ofKind: FeedStore.widgetKind) }
        updateFavoriteMealNotifications()
    }

    func update(_ settings: FamilySettings) throws {
        guard settings != self.settings else { return }
        try store.save(settings: settings)
        self.settings = settings
        WidgetCenter.shared.reloadTimelines(ofKind: FeedStore.widgetKind)
        updateFavoriteMealNotifications()
    }

    func updateFavoriteMealNotifications() {
        favoriteMealNotifications.update(content: content, settings: settings)
    }

    func requestFavoriteMealNotificationPermission() async {
        await favoriteMealNotifications.requestPermission()
        updateFavoriteMealNotifications()
    }
}

#if DEBUG
private actor SchoolCalendarFixtureFailures {
    private var remaining: Int

    init(count: Int) {
        remaining = count
    }

    func consume() -> Bool {
        guard remaining > 0 else { return false }
        remaining -= 1
        return true
    }
}
#endif
