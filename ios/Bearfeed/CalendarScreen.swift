import BearfeedCore
import SwiftUI

struct CalendarScreen: View {
    private enum Sheet: Identifiable {
        case settings
        case day(SchoolDate)

        var id: String {
            switch self {
            case .settings: "settings"
            case .day(let date): date.id
            }
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = CalendarModel()
    @State private var today = SchoolDate(.now)
    @State private var listPosition = ScrollPosition(idType: SchoolDate.self)
    @State private var sheet: Sheet?
    @State private var presentationHeight: CGFloat = 0

    private var firstWeekday: SchoolDate { today.firstOfMonth.weekdayOnOrAfter }

    private var weekdays: [SchoolDate] {
        let lastMonth = max(model.content.lastMonth(from: today), today.weekdayOnOrAfter.firstOfMonth)
        var months = [today.firstOfMonth]
        while let last = months.last, last < lastMonth {
            months.append(last.addingMonths(1))
        }
        return months.flatMap(\.monthDates).filter(\.isWeekday)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                schoolHeader
                if model.menuFailed || model.scheduleFailed {
                    refreshStatus
                } else if model.refreshing && model.content.menu == nil && model.content.schedule == nil {
                    ProgressView("Loading school days…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 10)
                }
                schoolDays
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Bearfeed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Today") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                            reveal(today)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { sheet = .settings }
                }
            }
            .sheet(item: $sheet) { presented in
                switch presented {
                case .settings:
                    SettingsScreen(model: model)
                case .day(let date):
                    DayDetail(day: model.content.day(date, settings: model.settings),
                              presentationHeight: presentationHeight)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { presentationHeight = $0 }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            today = SchoolDate(.now)
            Task { await model.refresh() }
            while !Task.isCancelled {
                let nextMidnight = today.addingDays(1).start
                do {
                    try await Task.sleep(for: .seconds(max(1, nextMidnight.timeIntervalSinceNow)))
                } catch { return }
                today = SchoolDate(.now)
                await model.refresh()
            }
        }
        .onOpenURL { url in
            guard let date = SchoolDate(widgetURL: url) else { return }
            reveal(date)
            sheet = .day(date)
        }
    }

    private var schoolHeader: some View {
        HStack(spacing: 12) {
            BearMascot().frame(width: 67, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text("Osborn Elementary")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline)
                    .foregroundStyle(Color.bearGold)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: 680)
        .background(Color.bearForest, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var refreshStatus: some View {
        HStack {
            if model.menuFailed && model.scheduleFailed {
                Text("Couldn’t update school days.")
            } else if model.menuFailed {
                Text("Couldn’t update the lunch menu.")
            } else {
                Text("Couldn’t update the day schedule.")
            }
            Spacer()
            Button("Retry") { Task { await model.refresh(force: true) } }
                .disabled(model.refreshing)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: 680)
        .padding(.horizontal)
        .padding(.vertical, 7)
    }

    private var schoolDays: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(weekdays) { date in
                    VStack(alignment: .leading, spacing: 8) {
                        let monday = date.mondayOfWeek
                        if date == monday || date == firstWeekday {
                            weekDivider(for: monday)
                        }
                        schoolDayRow(for: date)
                    }
                    .id(date)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 680)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .contentMargins(.vertical, 8, for: .scrollContent)
        .defaultScrollAnchor(.top)
        .scrollPosition($listPosition, anchor: .top)
        .onAppear { reveal(today) }
        .refreshable { await model.refresh(force: true) }
    }

    private func schoolDayRow(for date: SchoolDate) -> some View {
        let day = model.content.day(date, settings: model.settings)
        let row = DayRow(day: day, isToday: date == today)
        return Group {
            if day.lunch == .notListed {
                row
            } else {
                Button { sheet = .day(date) } label: { row }
                    .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("school-day-\(date.id)")
    }

    private func weekDivider(for monday: SchoolDate) -> some View {
        HStack(spacing: 10) {
            Text("Week of \(monday.formatted(.dateTime.month(.abbreviated).day()))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Rectangle()
                .fill(.quaternary)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func reveal(_ date: SchoolDate) {
        let target = min(max(date.weekdayOnOrAfter, firstWeekday), weekdays.last ?? firstWeekday)
        listPosition.scrollTo(id: target, anchor: .top)
    }
}

private struct DayRow: View {
    let day: CalendarDay
    let isToday: Bool

    @ScaledMetric(relativeTo: .title2) private var dateWidth = 44
    private var isMuted: Bool { day.lunch == .notListed }
    private var highlightsToday: Bool { isToday && !isMuted }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 1) {
                Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption)
                Text(day.date.day.formatted())
                    .font(.title2.bold().monospacedDigit())
            }
            .frame(minWidth: dateWidth)
            .padding(.vertical, 5)
            .background {
                if highlightsToday { RoundedRectangle(cornerRadius: 10).fill(Color.bearGold) }
            }
            .foregroundStyle(highlightsToday ? Color.bearForest : isMuted ? Color.secondary : Color.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))

            VStack(alignment: .leading, spacing: 5) {
                if isToday { Text("Today").font(.caption.bold()).foregroundStyle(.secondary) }
                if let cycle = day.schedule.day {
                    if isMuted {
                        day.schedule.label.font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    } else {
                        CycleLabel(day: cycle)
                    }
                }
                day.lunch.label
                    .font(day.lunch.lunch == nil ? .subheadline : .headline)
                    .foregroundStyle(day.lunch.lunch == nil ? .secondary : .primary)

                ForEach(day.specials) { special in
                    let activities = special.activities.map(\.decoratedName).joined(separator: "  ")
                    Text("\(special.name) · \(activities)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .saturation(isMuted ? 0 : 1)
                        .accessibilityLabel(Text("\(special.name), \(special.activityNames)"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(isMuted ? 0.45 : 1),
                    in: RoundedRectangle(cornerRadius: 15))
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .accessibilityElement(children: .combine)
    }
}
