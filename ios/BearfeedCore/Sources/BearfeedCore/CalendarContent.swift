import Foundation

public enum SchoolSpecial: Hashable, Identifiable, Sendable, Codable {
    case gym, music, spanish, art, library
    case custom(String)

    public static let choices: [Self] = [.gym, .music, .spanish, .art, .library]

    public var id: Self { self }

    public var name: String {
        switch self {
        case .gym: "Gym"
        case .music: "Music"
        case .spanish: "Spanish"
        case .art: "Art"
        case .library: "Library"
        case .custom(let name): name
        }
    }

    fileprivate init?(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        self = Self.choices.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? .custom(name)
    }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        guard let special = Self(name: try value.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Expected a special’s name.")
        }
        self = special
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(name)
    }
}

public enum SchoolGrade: String, CaseIterable, Codable, Sendable {
    case kindergarten = "K"
    case first = "1"
    case second = "2"
    case third = "3"
    case fourth = "4"
    case fifth = "5"
}

public struct ChildProfile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var grade: SchoolGrade?
    public var specials: [Int: [SchoolSpecial]] = [:]
    public var favoriteMeals: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case id, name, grade, specials, favoriteMeals }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        grade = try values.decodeIfPresent(SchoolGrade.self, forKey: .grade)
        favoriteMeals = try values.decodeIfPresent([String].self, forKey: .favoriteMeals) ?? []
        if let selections = try? values.decode([Int: [SchoolSpecial]].self, forKey: .specials) {
            specials = selections
        } else {
            let previous = try values.decode([Int: String].self, forKey: .specials)
            specials = previous.compactMapValues { label in
                guard let original = SchoolSpecial(name: label) else { return nil }
                let parts = label.components(separatedBy: CharacterSet(charactersIn: ",/&+").union(.newlines))
                let choices = parts.compactMap(SchoolSpecial.init(name:))
                if choices.count == parts.count && choices.allSatisfy(SchoolSpecial.choices.contains) {
                    return SchoolSpecial.choices.filter(choices.contains)
                }
                return [original]
            }
        }
    }

    func likes(_ meal: String) -> Bool {
        favoriteMeals.contains { favorite in
            let phrase = favorite.trimmingCharacters(in: .whitespacesAndNewlines)
            return !phrase.isEmpty && meal.localizedStandardContains(phrase)
        }
    }
}

public enum DayDisplayPriority: String, Codable, Sendable {
    case lunch, specials
}

public struct FamilySettings: Codable, Equatable, Sendable {
    public var children: [ChildProfile] = []
    public var dayDisplayPriority: DayDisplayPriority = .lunch
    public var rolloverEnabled = true
    public var cutoffHour = 15
    public var cutoffMinute = 0
    public var favoriteMealReminders = FavoriteMealReminderSettings()
    public var schoolCalendarVisibility: [String: Bool] = [:]

    var selectedGrades: Set<SchoolGrade> { Set(children.compactMap(\.grade)) }

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case children, dayDisplayPriority, rolloverEnabled, cutoffHour, cutoffMinute
        case favoriteMealReminders, schoolCalendarVisibility
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        children = try values.decode([ChildProfile].self, forKey: .children)
        dayDisplayPriority = try values.decodeIfPresent(DayDisplayPriority.self, forKey: .dayDisplayPriority) ?? .lunch
        rolloverEnabled = try values.decode(Bool.self, forKey: .rolloverEnabled)
        cutoffHour = try values.decode(Int.self, forKey: .cutoffHour)
        cutoffMinute = try values.decode(Int.self, forKey: .cutoffMinute)
        favoriteMealReminders = try values.decodeIfPresent(FavoriteMealReminderSettings.self,
                                                            forKey: .favoriteMealReminders) ?? .init()
        schoolCalendarVisibility = try values.decodeIfPresent([String: Bool].self, forKey: .schoolCalendarVisibility) ?? [:]
    }

    public func cutoff(on date: SchoolDate, in timeZone: TimeZone = .current) -> Date {
        date.time(hour: cutoffHour, minute: cutoffMinute, in: timeZone)
    }
}

public struct ChildSpecial: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let activities: [SchoolSpecial]

    public var activityNames: String { activities.map(\.name).joined(separator: ", ") }
}

public struct CalendarDay: Equatable, Sendable {
    public enum LunchStatus: Equatable, Sendable {
        case listed(Lunch)
        case notListed
        case unpublished
        case unavailable

        public var lunch: Lunch? {
            if case let .listed(lunch) = self { return lunch }
            return nil
        }
    }

    public enum ScheduleStatus: Equatable, Sendable {
        case scheduled(CycleDay)
        case unscheduled
        case unavailable

        public var day: CycleDay? {
            if case let .scheduled(day) = self { return day }
            return nil
        }
    }

    public let date: SchoolDate
    public let lunch: LunchStatus
    public let schedule: ScheduleStatus
    public let specials: [ChildSpecial]
    public let showsChildNames: Bool
    public let showsSpecialsFirst: Bool
    public let favoriteChildren: [String]
    public let events: [SchoolCalendarEvent]

    public var notices: [SchoolCalendarEvent] { events.filter(\.isScheduleChange) }
    public var regularEvents: [SchoolCalendarEvent] { events.filter { !$0.isScheduleChange } }
    public var isSchoolClosed: Bool { events.contains(where: \.isSchoolClosed) }

    public var widgetSpecial: SchoolSpecial? {
        let scheduled = Set(specials.flatMap(\.activities))
        let choices = SchoolSpecial.choices.filter(scheduled.contains)
        guard !choices.isEmpty else { return nil }
        return choices[(date.day - 1) % choices.count]
    }
}

public struct CalendarContent: Equatable, Sendable {
    public var menu: LunchMenu?
    public var schedule: DaySchedule?
    public var schoolCalendar: SchoolCalendar?

    public init(menu: LunchMenu? = nil, schedule: DaySchedule? = nil, schoolCalendar: SchoolCalendar? = nil) {
        self.menu = menu
        self.schedule = schedule
        self.schoolCalendar = schoolCalendar
    }

    public func lastMonth(from today: SchoolDate, settings: FamilySettings = .init()) -> SchoolDate {
        let firstMonth = today.firstOfMonth
        let menuMonth = menu?.publishedMonths.max().flatMap { SchoolDate(id: $0 + "-01") }
        let scheduleMonth = schedule?.lastDate?.firstOfMonth
        let calendarMonth = schoolCalendar?.lastDate(visibility: settings.schoolCalendarVisibility,
                                                     grades: settings.selectedGrades)?.firstOfMonth
        return max(firstMonth, menuMonth ?? firstMonth, scheduleMonth ?? firstMonth, calendarMonth ?? firstMonth)
    }

    public func schoolEvents(on date: SchoolDate, settings: FamilySettings) -> [SchoolCalendarEvent] {
        schoolCalendar?.events(on: date, visibility: settings.schoolCalendarVisibility,
                               grades: settings.selectedGrades) ?? []
    }

    public func day(_ date: SchoolDate, settings: FamilySettings) -> CalendarDay {
        let lunchStatus: CalendarDay.LunchStatus
        if let menu {
            if let lunch = menu.lunches[date.id] {
                lunchStatus = .listed(lunch)
            } else {
                lunchStatus = menu.publishedMonths.contains(date.monthKey) ? .notListed : .unpublished
            }
        } else {
            lunchStatus = .unavailable
        }

        let scheduleStatus: CalendarDay.ScheduleStatus
        if let cycle = schedule?.days[date.id] {
            scheduleStatus = .scheduled(cycle)
        } else if let last = schedule?.lastDate, date <= last,
                  let firstMonth = schedule?.days.keys.min()?.prefix(7), date.monthKey >= String(firstMonth) {
            scheduleStatus = .unscheduled
        } else {
            scheduleStatus = .unavailable
        }

        let specials: [ChildSpecial] = scheduleStatus.day.map { cycle in
            settings.children.compactMap { child in
                guard let activities = child.specials[cycle.rawValue], !activities.isEmpty else { return nil }
                return ChildSpecial(id: child.id, name: child.name, activities: activities)
            }
        } ?? []
        let favoriteChildren = lunchStatus.lunch.map { lunch in
            settings.children.filter { $0.likes(lunch.title) || $0.likes(lunch.alt) }.map(\.name)
        } ?? []
        return CalendarDay(date: date, lunch: lunchStatus, schedule: scheduleStatus, specials: specials,
                           showsChildNames: settings.children.count > 1,
                           showsSpecialsFirst: settings.dayDisplayPriority == .specials && !specials.isEmpty,
                           favoriteChildren: favoriteChildren,
                           events: schoolEvents(on: date, settings: settings))
    }

    public func widgetDay(at now: Date, settings: FamilySettings, in timeZone: TimeZone = .current) -> WidgetDay {
        let today = SchoolDate(now, in: timeZone)
        let current = day(today, settings: settings)
        guard settings.rolloverEnabled else { return WidgetDay(day: current, period: .today) }
        if current.schedule.day != nil && now < settings.cutoff(on: today, in: timeZone) {
            return WidgetDay(day: current, period: .today)
        }
        if let next = schedule?.nextDate(after: today) {
            return WidgetDay(day: day(next, settings: settings), period: .nextSchoolDay)
        }
        return WidgetDay(day: current, period: .noUpcomingDay)
    }

    public func widgetTransitions(from now: Date, settings: FamilySettings, days: Int = 7,
                                  in timeZone: TimeZone = .current) -> [WidgetTransition] {
        let today = SchoolDate(now, in: timeZone)
        var entries = [WidgetTransition(date: now, content: widgetDay(at: now, settings: settings, in: timeZone))]
        for offset in 0..<days {
            let date = today.addingDays(offset)
            let start = date.start(in: timeZone)
            let boundaries = settings.rolloverEnabled ? [start, settings.cutoff(on: date, in: timeZone)] : [start]
            for time in boundaries where time > now {
                let content = widgetDay(at: time, settings: settings, in: timeZone)
                if entries.last?.content != content {
                    entries.append(WidgetTransition(date: time, content: content))
                }
            }
        }
        return entries
    }
}

public struct WidgetDay: Equatable, Sendable {
    public enum Period: Equatable, Sendable {
        case today, nextSchoolDay, noUpcomingDay
    }

    public let day: CalendarDay
    public let period: Period
}

public struct WidgetTransition: Equatable, Sendable {
    public let date: Date
    public let content: WidgetDay
}
