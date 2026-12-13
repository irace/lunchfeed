import Foundation

public struct SchoolCalendarNotice: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case schoolClosed, earlyDismissal
    }

    public let kind: Kind
    public let title: String
    public let dismissalTime: Date?
}

public struct SchoolCalendar: Codable, Equatable, Sendable {
    public let noticesByDate: [String: [SchoolCalendarNotice]]

    public var lastDate: SchoolDate? { noticesByDate.keys.max().flatMap(SchoolDate.init(id:)) }

    public static func parse(_ data: Data) throws -> Self {
        guard let text = String(data: data, encoding: .utf8)?.unfoldedICalendar,
              text.hasPrefix("BEGIN:VCALENDAR\n"), text.hasSuffix("\nEND:VCALENDAR"),
              text.contains("\nVERSION:2.0\n") else { throw FeedError.invalidSchoolCalendar }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = SchoolDate.calendar
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"

        var notices: [String: [SchoolCalendarNotice]] = [:]
        for block in text.components(separatedBy: "\nBEGIN:VEVENT\n").dropFirst() {
            let event = block.split(separator: "\n")
            guard let end = event.firstIndex(of: "END:VEVENT") else { throw FeedError.invalidSchoolCalendar }
            let lines = event[..<end]
            guard property("STATUS", in: lines)?.value.uppercased() != "CANCELLED",
                  let summary = property("SUMMARY", in: lines)?.value else { continue }
            let title = summary.replacing(/\\([nN,;\\])/) { match in
                match.1.lowercased() == "n" ? " " : String(match.1)
            }.trimmingCharacters(in: .whitespaces)
            guard let kind = noticeKind(for: title) else { continue }
            guard let start = property("DTSTART", in: lines) else { throw FeedError.invalidSchoolCalendar }

            let startDate = try eventDate(start, formatter: formatter)
            let notice = SchoolCalendarNotice(kind: kind, title: title,
                                              dismissalTime: kind == .earlyDismissal ? startDate.time : nil)
            if startDate.time == nil, let end = property("DTEND", in: lines) {
                // iCalendar's all-day end date is exclusive.
                let endDate = try eventDate(end, formatter: formatter)
                guard endDate.time == nil, endDate.day > startDate.day else { throw FeedError.invalidSchoolCalendar }
                var day = startDate.day
                while day < endDate.day {
                    if day.isWeekday { notices[day.id, default: []].append(notice) }
                    day = day.addingDays(1)
                }
            } else if startDate.day.isWeekday {
                notices[startDate.day.id, default: []].append(notice)
            }
        }

        let uniqueNotices = notices.mapValues { entries in
            var seen = Set<SchoolCalendarNotice>()
            return entries.filter { seen.insert($0).inserted }
        }
        return Self(noticesByDate: uniqueNotices)
    }

    private static func noticeKind(for title: String) -> SchoolCalendarNotice.Kind? {
        let name = title.lowercased()
        if name == "labor day" || name.contains(/^(no school|school closed)\b/) { return .schoolClosed }
        if name.contains(/^early dismissal\b/) { return .earlyDismissal }
        return nil
    }

    private struct Property {
        let parameters: [Substring]
        let value: Substring
    }

    private static func property(_ name: String, in lines: ArraySlice<Substring>) -> Property? {
        for line in lines {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let header = parts[0].split(separator: ";")
            if let key = header.first, key == name {
                return Property(parameters: Array(header.dropFirst()), value: parts[1])
            }
        }
        return nil
    }

    private static func eventDate(_ property: Property, formatter: DateFormatter) throws -> (day: SchoolDate, time: Date?) {
        let value = property.value
        if value.count == 8 {
            let id = "\(value.prefix(4))-\(value.dropFirst(4).prefix(2))-\(value.suffix(2))"
            guard let day = SchoolDate(id: id) else { throw FeedError.invalidSchoolCalendar }
            return (day, nil)
        }

        let zonedInUTC = value.hasSuffix("Z")
        let time = String(zonedInUTC ? value.dropLast() : value)
        if zonedInUTC {
            formatter.timeZone = .gmt
        } else if let tzid = property.parameters.first(where: { $0.hasPrefix("TZID=") }) {
            let identifier = tzid.dropFirst("TZID=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard let zone = TimeZone(identifier: identifier) else { throw FeedError.invalidSchoolCalendar }
            formatter.timeZone = zone
        } else {
            formatter.timeZone = SchoolDate.timeZone
        }
        guard let date = formatter.date(from: time), formatter.string(from: date) == time else {
            throw FeedError.invalidSchoolCalendar
        }
        return (SchoolDate(date), date)
    }
}

extension String {
    var unfoldedICalendar: String {
        replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
