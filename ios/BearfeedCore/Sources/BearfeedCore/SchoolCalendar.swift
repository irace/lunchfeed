import Foundation

public struct SchoolCalendarCategory: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let defaultVisible: Bool
}

public struct SchoolCalendarEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let categoryId: String
    public let grades: [SchoolGrade]
    public let notice: String?
    public let startDate: SchoolDate
    public let endDateExclusive: SchoolDate
    public let startsAt: String?
    public let endsAt: String?
    public let location: String?
    public let description: String?
    public let url: URL?

    public var isScheduleChange: Bool { notice != nil }
    public var isSchoolClosed: Bool { notice == "closure" }
    public var startTime: Date? { Self.timestamp(startsAt) }
    public var endTime: Date? { Self.timestamp(endsAt) }

    private static func timestamp(_ value: String?) -> Date? {
        guard let value else { return nil }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains(".")).parse(value)
    }
}

public struct SchoolCalendar: Codable, Equatable, Sendable {
    private static let feedVersion = 2

    public let version: Int
    public let categories: [SchoolCalendarCategory]
    public let events: [SchoolCalendarEvent]
    private let defaultVisibility: [String: Bool]
    private let eventsByDate: [SchoolDate: [SchoolCalendarEvent]]
    var eventDates: some Sequence<SchoolDate> { eventsByDate.keys }

    private enum CodingKeys: String, CodingKey { case version, categories, events }

    public static func parse(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data)
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) == Self.feedVersion else {
            throw FeedError.invalidSchoolCalendar
        }
        try self.init(categories: values.decode([SchoolCalendarCategory].self, forKey: .categories),
                      events: values.decode([SchoolCalendarEvent].self, forKey: .events))
    }

    private init(categories: [SchoolCalendarCategory], events: [SchoolCalendarEvent]) throws {
        let categoryIDs = Set(categories.map(\.id))
        guard !categories.isEmpty, categoryIDs.count == categories.count,
              Set(events.map(\.id)).count == events.count else { throw FeedError.invalidSchoolCalendar }

        var eventsByDate: [SchoolDate: [SchoolCalendarEvent]] = [:]
        for event in events {
            guard !event.id.isEmpty, !event.title.isEmpty, categoryIDs.contains(event.categoryId),
                  event.startDate < event.endDateExclusive,
                  event.startsAt == nil || event.startTime != nil,
                  event.endsAt == nil || event.endTime != nil else { throw FeedError.invalidSchoolCalendar }
            var date = event.startDate
            while date < event.endDateExclusive {
                if date.isWeekday || !event.isScheduleChange { eventsByDate[date, default: []].append(event) }
                date = date.addingDays(1)
            }
        }
        self.version = Self.feedVersion
        self.categories = categories
        self.events = events
        self.eventsByDate = eventsByDate
        self.defaultVisibility = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.defaultVisible) })
    }

    func events(on date: SchoolDate, visibility: [String: Bool], grades: Set<SchoolGrade>) -> [SchoolCalendarEvent] {
        eventsByDate[date, default: []].filter { isVisible($0, preferences: visibility, grades: grades) }
    }

    func lastDate(visibility: [String: Bool], grades: Set<SchoolGrade>) -> SchoolDate? {
        events.lazy.filter { isVisible($0, preferences: visibility, grades: grades) }
            .map(\.endDateExclusive).max()?.addingDays(-1)
    }

    private func isVisible(_ event: SchoolCalendarEvent, preferences: [String: Bool], grades: Set<SchoolGrade>) -> Bool {
        let categoryVisible = preferences[event.categoryId] ?? defaultVisibility[event.categoryId] ?? false
        return categoryVisible && (event.isScheduleChange || event.grades.isEmpty || grades.isEmpty
                                   || !grades.isDisjoint(with: event.grades))
    }
}
