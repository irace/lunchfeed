import Foundation

public struct ChildProfile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var specials: [Int: String] = [:]

    public init() {}

    public func special(on day: CycleDay) -> String? {
        guard let value = specials[day.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }
}

public struct FamilySettings: Codable, Equatable, Sendable {
    public var children: [ChildProfile] = []
    public var rolloverEnabled = true
    public var cutoffHour = 15
    public var cutoffMinute = 0

    public init() {}

    public func cutoff(on date: SchoolDate) -> Date {
        date.time(hour: cutoffHour, minute: cutoffMinute)
    }
}

public struct ChildSpecial: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let special: String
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
}

public struct CalendarContent: Equatable, Sendable {
    public var menu: LunchMenu?
    public var schedule: DaySchedule?

    public init(menu: LunchMenu? = nil, schedule: DaySchedule? = nil) {
        self.menu = menu
        self.schedule = schedule
    }

    public func lastMonth(from today: SchoolDate) -> SchoolDate {
        let menuMonth = menu?.publishedMonths.max().flatMap { SchoolDate(id: $0 + "-01") }
        let scheduleMonth = schedule?.lastDate?.firstOfMonth
        return max(today.firstOfMonth, menuMonth ?? today.firstOfMonth, scheduleMonth ?? today.firstOfMonth)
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

        let specials = scheduleStatus.day.map { cycle in
            settings.children.compactMap { child in
                child.special(on: cycle).map {
                    ChildSpecial(id: child.id, name: child.name, special: $0)
                }
            }
        } ?? []
        return CalendarDay(date: date, lunch: lunchStatus, schedule: scheduleStatus, specials: specials)
    }

    public func widgetDay(at now: Date, settings: FamilySettings) -> WidgetDay {
        let today = SchoolDate(now)
        let current = day(today, settings: settings)
        guard settings.rolloverEnabled else { return WidgetDay(day: current, period: .today) }
        if current.schedule.day != nil && now < settings.cutoff(on: today) {
            return WidgetDay(day: current, period: .today)
        }
        if let next = schedule?.nextDate(after: today) {
            return WidgetDay(day: day(next, settings: settings), period: .nextSchoolDay)
        }
        return WidgetDay(day: current, period: .noUpcomingDay)
    }

    public func widgetTransitions(from now: Date, settings: FamilySettings, days: Int = 7) -> [WidgetTransition] {
        let today = SchoolDate(now)
        var entries = [WidgetTransition(date: now, content: widgetDay(at: now, settings: settings))]
        for offset in 0..<days {
            let date = today.addingDays(offset)
            let boundaries = settings.rolloverEnabled ? [date.start, settings.cutoff(on: date)] : [date.start]
            for time in boundaries where time > now {
                let content = widgetDay(at: time, settings: settings)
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
