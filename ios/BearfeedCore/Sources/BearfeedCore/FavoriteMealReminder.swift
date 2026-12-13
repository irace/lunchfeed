import Foundation

public struct FavoriteMealReminderSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var hour = 19
    public var minute = 0

    public init() {}

    public func time(on date: SchoolDate, in timeZone: TimeZone = .current) -> Date {
        date.time(hour: hour, minute: minute, in: timeZone)
    }
}

public struct FavoriteMealReminder: Equatable, Sendable {
    public let schoolDate: SchoolDate
    public let fireDate: Date
    public let meals: [String]
}

extension CalendarContent {
    public func upcomingFavoriteMealReminders(after now: Date, settings: FamilySettings,
                                              in timeZone: TimeZone = .current) -> [FavoriteMealReminder] {
        let reminders = settings.favoriteMealReminders
        guard reminders.enabled, (0..<24).contains(reminders.hour), (0..<60).contains(reminders.minute),
              let menu else { return [] }

        let today = SchoolDate(now, in: timeZone)
        return menu.lunches.sorted { $0.key < $1.key }.compactMap { id, lunch in
            guard let date = SchoolDate(id: id), date.isWeekday, date > today else { return nil }
            let fireDate = reminders.time(on: date.addingDays(-1), in: timeZone)
            guard fireDate > now else { return nil }
            let options = lunch.title == lunch.alt ? [lunch.title] : [lunch.title, lunch.alt]
            let meals = options.filter { meal in settings.children.contains { $0.likes(meal) } }
            guard !meals.isEmpty else { return nil }
            return FavoriteMealReminder(schoolDate: date, fireDate: fireDate, meals: meals)
        }
    }
}
