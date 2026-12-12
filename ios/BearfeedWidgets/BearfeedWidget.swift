import BearfeedCore
import SwiftUI
import WidgetKit

@main
struct BearfeedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FeedStore.widgetKind, provider: SchoolDayProvider()) { entry in
            SchoolDayWidgetView(entry: entry)
                .containerBackground(Color.bearForest, for: .widget)
                .widgetURL(entry.content.day.date.widgetURL)
        }
        .configurationDisplayName("Bearfeed")
        .description("Osborn’s lunch and cycle day, with specials in the medium widget.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SchoolDayEntry: TimelineEntry {
    let date: Date
    let content: WidgetDay
}

struct SchoolDayProvider: TimelineProvider {
    private let store = FeedStore()

    func placeholder(in context: Context) -> SchoolDayEntry {
        Self.previewEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (SchoolDayEntry) -> Void) {
        if context.isPreview {
            completion(Self.previewEntry())
            return
        }
        let now = Date.now
        completion(SchoolDayEntry(date: now, content: store.cached().widgetDay(at: now, settings: store.settings())))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SchoolDayEntry>) -> Void) {
        Task {
            let result = await store.refresh(maxAge: 6 * 60 * 60)
            let now = Date.now
            let entries = result.content.widgetTransitions(from: now, settings: store.settings()).map {
                SchoolDayEntry(date: $0.date, content: $0.content)
            }
            let refreshInterval: TimeInterval = result.menuFailed || result.scheduleFailed ? 60 * 60 : 6 * 60 * 60
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(refreshInterval))))
        }
    }

    static func previewEntry() -> SchoolDayEntry {
        let date = SchoolDate(.now)
        let menu = try? LunchMenu.parse(Data("""
            {"school":"Osborn","month":"\(date.monthKey)",
             "days":{"\(date.id)":{"title":"Grilled Cheese","alt":"","sides":[],"notes":[]}}}
            """.utf8))
        let schedule = try? DaySchedule.parse(Data("""
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            DTSTART;VALUE=DATE:\(date.id.replacingOccurrences(of: "-", with: ""))
            SUMMARY:Day 3
            END:VEVENT
            END:VCALENDAR
            """.utf8))
        var settings = FamilySettings()
        settings.rolloverEnabled = false
        let sampleSpecials: [(String, [SchoolSpecial])] = [("Sam", [.gym, .art]), ("Alex", [.music])]
        settings.children = sampleSpecials.map { name, specials in
            var child = ChildProfile()
            child.name = name
            child.specials[3] = specials
            return child
        }
        return SchoolDayEntry(date: date.start,
                              content: CalendarContent(menu: menu, schedule: schedule)
                                .widgetDay(at: date.start, settings: settings))
    }
}

struct SchoolDayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @ScaledMetric(relativeTo: .caption2) private var specialRowHeight: CGFloat = 14
    let entry: SchoolDayEntry

    private var day: CalendarDay { entry.content.day }

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        dateHeader
                        Spacer(minLength: 0)
                        mascot.frame(width: 44, height: 44)
                    }
                    Spacer(minLength: 0)
                    lunch
                    schedule
                }
            } else {
                mediumLayout
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var mediumLayout: some View {
        GeometryReader { space in
            let artworkTopInset: CGFloat = 16
            let bearSize = max(0, min(space.size.width * 0.32, space.size.height - artworkTopInset))
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    dateHeader.fixedSize(horizontal: false, vertical: true)
                    lunch.fixedSize(horizontal: false, vertical: true)
                    if !day.specials.isEmpty { specials }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                ZStack(alignment: .topTrailing) {
                    mascot
                        .frame(width: bearSize, height: bearSize)
                        .padding(.top, artworkTopInset)
                    schedule
                }
                .frame(width: bearSize, height: space.size.height, alignment: .trailing)
            }
        }
    }

    private var dateHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch entry.content.period {
            case .today:
                Text("Today")
            case .nextSchoolDay:
                Text("Next school day")
            case .noUpcomingDay:
                Text("Next school day unavailable")
            }
            Text(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .foregroundStyle(.white.opacity(0.85))
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Color.bearGold)
        .widgetAccentable()
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }

    private var mascot: some View {
        bearImage
            .resizable()
            .widgetAccentedRenderingMode(.desaturated)
            .scaledToFit()
            .accessibilityHidden(true)
    }

    private var bearImage: Image {
        switch day.widgetSpecial {
        case .gym?: Image(.bearGym)
        case .music?: Image(.bearMusic)
        case .spanish?: Image(.bearSpanish)
        case .art?: Image(.bearArt)
        case .library?: Image(.bearLibrary)
        case .custom?, nil: Image(.bear)
        }
    }

    private var lunch: some View {
        day.lunch.label
            .font((family == .systemSmall ? Font.subheadline : .callout).bold())
            .lineLimit(3)
            .minimumScaleFactor(0.82)
            .accessibilityLabel(Text("Lunch, \(day.lunch.label)"))
    }

    @ViewBuilder
    private var schedule: some View {
        if let cycle = day.schedule.day {
            if renderingMode == .fullColor {
                CycleLabel(day: cycle)
            } else {
                day.schedule.label.font(.caption.weight(.semibold)).widgetAccentable()
            }
        } else {
            day.schedule.label
                .font(.caption2)
                .lineLimit(2)
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var specials: some View {
        GeometryReader { space in
            let gap: CGFloat = 2
            let capacity = max(1, Int((space.size.height + gap) / (specialRowHeight + gap)))
            let visible = day.specials.count <= capacity ? day.specials.count : capacity - 1
            specialRows(count: visible, gap: gap)
        }
        .frame(minHeight: specialRowHeight)
    }

    private func specialRows(count: Int, gap: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(day.specials.prefix(count)) { special in
                let label = day.showsChildNames
                    ? Text("\(special.name) · \(special.activityNames)") : Text(special.activityNames)
                label
                    .lineLimit(1)
                    .frame(height: specialRowHeight)
                    .privacySensitive()
            }
            if day.specials.count > count {
                Text("+\(day.specials.count - count) more")
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .frame(height: specialRowHeight)
            }
        }
        .font(.caption2)
    }
}

#Preview(as: .systemSmall) {
    BearfeedWidget()
} timeline: {
    SchoolDayProvider.previewEntry()
}

#Preview(as: .systemMedium) {
    BearfeedWidget()
} timeline: {
    SchoolDayProvider.previewEntry()
}
