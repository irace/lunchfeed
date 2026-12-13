import Foundation

/// A civil date in Osborn's school calendar.
public struct SchoolDate: Hashable, Comparable, Sendable, Codable, Identifiable {
    public static let timeZone = TimeZone(identifier: "America/New_York")!
    public static var calendar: Calendar { calendar(in: timeZone) }

    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 1
        return calendar
    }

    public let id: String
    public var monthKey: String { String(id.prefix(7)) }
    public var day: Int { Self.calendar.component(.day, from: start) }
    public var weekday: Int { Self.calendar.component(.weekday, from: start) }
    public var isWeekday: Bool { (2...6).contains(weekday) }
    public var start: Date { start(in: Self.timeZone) }

    public func start(in timeZone: TimeZone) -> Date {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        let calendar = Self.calendar(in: timeZone)
        let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
        return calendar.startOfDay(for: date)
    }

    public init(_ date: Date, in timeZone: TimeZone = Self.timeZone) {
        let parts = Self.calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        id = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public init?(id: String) {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), (1...9999).contains(year),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day),
              let date = Self.calendar.date(from: DateComponents(year: year, month: month, day: day)),
              Self(date).id == id else { return nil }
        self.id = id
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let id = try container.decode(String.self)
        guard let date = Self(id: id) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid school date.")
        }
        self = date
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }

    public static func < (left: Self, right: Self) -> Bool { left.id < right.id }

    public var firstOfMonth: Self { Self(id: monthKey + "-01")! }

    public var mondayOfWeek: Self {
        let day = weekday
        return addingDays(day == 1 ? -6 : 2 - day)
    }

    public var weekdayOnOrAfter: Self {
        switch weekday {
        case 7: addingDays(2)
        case 1: addingDays(1)
        default: self
        }
    }

    public var monthDates: [Self] {
        let first = firstOfMonth
        return Self.calendar.range(of: .day, in: .month, for: first.start)!.map {
            first.addingDays($0 - 1)
        }
    }

    public func addingDays(_ count: Int) -> Self {
        Self(Self.calendar.date(byAdding: .day, value: count, to: start)!)
    }

    public func addingMonths(_ count: Int) -> Self {
        Self(Self.calendar.date(byAdding: .month, value: count, to: firstOfMonth.start)!)
    }

    public func time(hour: Int, minute: Int, in timeZone: TimeZone = Self.timeZone) -> Date {
        Self.calendar(in: timeZone).date(bySettingHour: hour, minute: minute, second: 0, of: start(in: timeZone),
                                        matchingPolicy: .nextTime, repeatedTimePolicy: .first)!
    }

    public func formatted(_ format: Date.FormatStyle) -> String {
        var format = format
        format.timeZone = Self.timeZone
        format.calendar = Self.calendar
        return start.formatted(format)
    }
}
