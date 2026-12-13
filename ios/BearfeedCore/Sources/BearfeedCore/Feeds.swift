import Foundation

public enum CycleDay: Int, Codable, CaseIterable, Sendable, Identifiable {
    case one = 1, two, three, four, five, six

    public var id: Int { rawValue }
}

public struct Lunch: Codable, Equatable, Sendable {
    public let title: String
    public let sides: [String]
    public let alt: String
    public let notes: [String]
}

public struct LunchMenu: Codable, Equatable, Sendable {
    public let publishedMonths: Set<String>
    public let lunches: [String: Lunch]

    public static func parse(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        let months: [Month]
        if let feed = try? decoder.decode(RollingFeed.self, from: data) {
            guard feed.school == "Osborn" else { throw FeedError.invalidMenu }
            months = feed.months
        } else {
            months = [try decoder.decode(Month.self, from: data)]
        }

        guard !months.isEmpty else { throw FeedError.invalidMenu }
        var published = Set<String>()
        var lunches: [String: Lunch] = [:]
        for month in months {
            guard month.school == "Osborn", SchoolDate(id: month.month + "-01") != nil,
                  published.insert(month.month).inserted else { throw FeedError.invalidMenu }
            for (id, lunch) in month.days {
                guard let date = SchoolDate(id: id), date.monthKey == month.month,
                      !lunch.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw FeedError.invalidMenu
                }
                lunches[id] = lunch
            }
        }
        return Self(publishedMonths: published, lunches: lunches)
    }

    private struct RollingFeed: Decodable {
        let school: String
        let months: [Month]
    }

    private struct Month: Decodable {
        let school: String
        let month: String
        let days: [String: Lunch]
    }
}

public struct DaySchedule: Codable, Equatable, Sendable {
    public let days: [String: CycleDay]

    public var lastDate: SchoolDate? { days.keys.max().flatMap(SchoolDate.init(id:)) }

    public func nextDate(after date: SchoolDate) -> SchoolDate? {
        days.keys.lazy.filter { $0 > date.id }.min().flatMap(SchoolDate.init(id:))
    }

    public static func parse(_ data: Data) throws -> Self {
        guard let text = String(data: data, encoding: .utf8) else { throw FeedError.invalidSchedule }
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard unfolded.hasPrefix("BEGIN:VCALENDAR\n"), unfolded.hasSuffix("\nEND:VCALENDAR") else {
            throw FeedError.invalidSchedule
        }

        var days: [String: CycleDay] = [:]
        for block in unfolded.components(separatedBy: "\nBEGIN:VEVENT\n").dropFirst() {
            let event = block.components(separatedBy: "\nEND:VEVENT")
            guard event.count == 2 else { throw FeedError.invalidSchedule }
            let properties = event[0].split(separator: "\n")
            guard let start = properties.first(where: { $0.hasPrefix("DTSTART:") || $0.hasPrefix("DTSTART;") }),
                  let value = start.split(separator: ":", maxSplits: 1).last, value.count == 8,
                  let summary = properties.first(where: { $0.hasPrefix("SUMMARY:") }),
                  summary.hasPrefix("SUMMARY:Day "),
                  let number = Int(summary.dropFirst("SUMMARY:Day ".count)),
                  let cycle = CycleDay(rawValue: number) else { throw FeedError.invalidSchedule }
            let id = "\(value.prefix(4))-\(value.dropFirst(4).prefix(2))-\(value.suffix(2))"
            guard SchoolDate(id: id) != nil, days[id].map({ $0 == cycle }) ?? true else {
                throw FeedError.invalidSchedule
            }
            days[id] = cycle
        }
        guard !days.isEmpty else { throw FeedError.invalidSchedule }
        return Self(days: days)
    }
}

public enum FeedError: Error {
    case invalidMenu
    case invalidSchedule
    case invalidSchoolCalendar
    case invalidResponse
}
