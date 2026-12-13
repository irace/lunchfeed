import Foundation

public struct CalendarSearchResult: Identifiable, Equatable, Sendable {
    public let date: SchoolDate
    public let matches: [String]

    public var id: SchoolDate { date }
}

public extension CalendarContent {
    func search(_ text: String, settings: FamilySettings) -> [CalendarSearchResult] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }

        var dates: Set<SchoolDate> = []
        if let menu { dates.formUnion(menu.lunches.keys.compactMap(SchoolDate.init(id:))) }
        if let schedule { dates.formUnion(schedule.days.keys.compactMap(SchoolDate.init(id:))) }
        if let schoolCalendar { dates.formUnion(schoolCalendar.eventDates) }

        return dates.sorted().compactMap { date in
            let day = day(date, settings: settings)
            var fields: [String] = []
            if let lunch = day.lunch.lunch {
                fields += [lunch.title, lunch.alt] + lunch.sides + lunch.notes
            }
            if let cycle = day.schedule.day { fields.append("Day \(cycle.rawValue)") }
            fields += day.specials.flatMap { $0.activities.map(\.name) }
            fields += day.events.map { event in
                guard !event.isScheduleChange, let location = event.location, !location.isEmpty else {
                    return event.title
                }
                return "\(event.title) · \(location)"
            }

            var seen: Set<String> = []
            let matches = fields.filter { $0.localizedStandardContains(query) && seen.insert($0).inserted }
            guard !matches.isEmpty else { return nil }
            return CalendarSearchResult(date: date, matches: matches)
        }
    }
}
