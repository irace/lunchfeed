import Foundation

public struct FeedStore: Sendable {
    public static let groupID = "group.me.irace.bearfeed"
    public static let widgetKind = "BearfeedSchoolDay"

    private static let menuURL = URL(string: "https://irace.me/lunchfeed/rye-lunch-latest.json")!
    private static let scheduleURL = URL(string: "https://irace.me/lunchfeed/osborn-day-schedule.ics")!
    private static let schoolCalendarURL = URL(string: "https://irace.me/lunchfeed/osborn-school-calendar.json")!
    private static let schoolCalendarFile = "school-events.json"

    private let directory: URL?
    private let load: @Sendable (URL) async throws -> Data

    public init(
        directory: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID),
        load: @escaping @Sendable (URL) async throws -> Data = { url in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw FeedError.invalidResponse
            }
            return data
        }
    ) {
        self.directory = directory
        self.load = load
    }

    public func settings() -> FamilySettings {
        read(FamilySettings.self, file: "family.json") ?? FamilySettings()
    }

    public func save(settings: FamilySettings) throws {
        let url = try fileURL("family.json")
        try JSONEncoder().encode(settings).write(to: url, options: .atomic)
    }

    public func cached() -> CalendarContent {
        CalendarContent(menu: read(Record<LunchMenu>.self, file: "menu.json")?.value,
                        schedule: read(Record<DaySchedule>.self, file: "schedule.json")?.value,
                        schoolCalendar: read(Record<SchoolCalendar>.self, file: Self.schoolCalendarFile)?.value
                            ?? legacySchoolCalendar())
    }

    public func refresh(previous: CalendarContent = .init(), maxAge: TimeInterval) async -> RefreshResult {
        async let menu = refresh(Self.menuURL, file: "menu.json", maxAge: maxAge,
                                 previous: previous.menu, parse: LunchMenu.parse)
        async let schedule = refresh(Self.scheduleURL, file: "schedule.json", maxAge: maxAge,
                                     previous: previous.schedule, parse: DaySchedule.parse)
        async let schoolCalendar = refresh(Self.schoolCalendarURL, file: Self.schoolCalendarFile, maxAge: maxAge,
                                           previous: previous.schoolCalendar ?? legacySchoolCalendar(),
                                           parse: SchoolCalendar.parse)
        let (menuResult, scheduleResult, calendarResult) = await (menu, schedule, schoolCalendar)
        return RefreshResult(content: CalendarContent(menu: menuResult.value, schedule: scheduleResult.value,
                                                      schoolCalendar: calendarResult.value),
                             menuFailed: menuResult.failed, scheduleFailed: scheduleResult.failed,
                             schoolCalendarFailed: calendarResult.failed)
    }

    private func legacySchoolCalendar() -> SchoolCalendar? {
        let saved = read(Record<SchoolCalendar.LegacyCache>.self, file: "school-calendar.json")
        return try? saved?.value.calendar()
    }

    private func refresh<Value: Codable & Sendable>(
        _ source: URL, file: String, maxAge: TimeInterval, previous: Value?,
        parse: @Sendable (Data) throws -> Value
    ) async -> FetchResult<Value> {
        let requestedAt = Date()
        let cached = read(Record<Value>.self, file: file)
        if let cached, requestedAt.timeIntervalSince(cached.requestedAt) < maxAge {
            return FetchResult(value: cached.value, failed: false)
        }

        do {
            let value = try parse(await load(source))
            try Task.checkCancellation()
            let record = Record(requestedAt: requestedAt, value: value)
            return FetchResult(value: persist(record, file: file), failed: false)
        } catch {
            let latest = read(Record<Value>.self, file: file)
            return FetchResult(value: latest?.value ?? cached?.value ?? previous, failed: !Task.isCancelled)
        }
    }

    private func persist<Value: Codable & Sendable>(_ record: Record<Value>, file: String) -> Value {
        guard let url = try? fileURL(file) else { return record.value }
        var value = record.value
        var error: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &error) { target in
            if let latest = decode(Record<Value>.self, at: target), latest.requestedAt > record.requestedAt {
                value = latest.value
            } else if let bytes = try? JSONEncoder().encode(record) {
                try? bytes.write(to: target, options: .atomic)
            }
        }
        return value
    }

    private func fileURL(_ file: String) throws -> URL {
        guard let directory else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(file)
    }

    private func read<Value: Decodable>(_ type: Value.Type, file: String) -> Value? {
        guard let url = directory?.appendingPathComponent(file) else { return nil }
        return decode(type, at: url)
    }

    private func decode<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private struct Record<Value: Codable & Sendable>: Codable, Sendable {
        let requestedAt: Date
        let value: Value
    }

    private struct FetchResult<Value: Sendable>: Sendable {
        let value: Value?
        let failed: Bool
    }
}

public struct RefreshResult: Sendable {
    public let content: CalendarContent
    public let menuFailed: Bool
    public let scheduleFailed: Bool
    public let schoolCalendarFailed: Bool
}

public extension SchoolDate {
    var widgetURL: URL { URL(string: "bearfeed://calendar/\(id)")! }

    init?(widgetURL: URL) {
        guard widgetURL.scheme == "bearfeed", widgetURL.host() == "calendar", widgetURL.pathComponents.count == 2
        else { return nil }
        self.init(id: widgetURL.lastPathComponent)
    }
}
