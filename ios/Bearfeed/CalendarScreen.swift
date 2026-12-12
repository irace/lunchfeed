import BearfeedCore
import SwiftUI

struct CalendarScreen: View {
    private enum Mode: String { case list, grid }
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
    @AppStorage("calendarMode") private var mode: Mode = .list
    @State private var model = CalendarModel()
    @State private var today = SchoolDate(.now)
    @State private var gridMonth = SchoolDate(.now).firstOfMonth
    @State private var listTarget = SchoolDate(.now)
    @State private var listPosition = ScrollPosition(idType: SchoolDate.self)
    @State private var sheet: Sheet?

    private var lastMonth: SchoolDate { model.content.lastMonth(from: today) }

    private var months: [SchoolDate] {
        var months = [today.firstOfMonth]
        while let last = months.last, last < lastMonth {
            months.append(last.addingMonths(1))
        }
        return months
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                calendarHeader
                if model.menuFailed || model.scheduleFailed {
                    refreshStatus
                } else if model.refreshing && model.content.menu == nil && model.content.schedule == nil {
                    ProgressView("Loading calendar…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 10)
                }
                if mode == .list {
                    calendarList
                } else {
                    calendarGrid
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Bearfeed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Today", systemImage: "calendar") { reveal(today) }
                        .labelStyle(.titleOnly)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        changeMode()
                    } label: {
                        Label(mode == .list ? "Month Grid" : "Calendar List",
                              systemImage: mode == .list ? "square.grid.3x3" : "list.bullet")
                    }
                    Button("Settings", systemImage: "gearshape") { sheet = .settings }
                }
            }
            .sheet(item: $sheet) { presented in
                switch presented {
                case .settings:
                    SettingsScreen(model: model)
                case .day(let date):
                    DayDetail(day: model.content.day(date, settings: model.settings))
                }
            }
        }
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
        .onChange(of: today.firstOfMonth) { _, firstMonth in
            gridMonth = min(max(gridMonth, firstMonth), lastMonth)
            if listTarget < firstMonth { listTarget = today }
        }
        .onChange(of: lastMonth) { _, last in
            gridMonth = min(gridMonth, last)
            if listTarget.firstOfMonth > last { listTarget = last }
        }
        .onOpenURL { url in
            guard let date = SchoolDate(widgetURL: url) else { return }
            reveal(date)
            sheet = .day(date)
        }
    }

    private var calendarHeader: some View {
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
                Text("Couldn’t update the calendar.")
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

    private var calendarList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(months.flatMap(\.monthDates)) { date in
                    VStack(alignment: .leading, spacing: 8) {
                        if date.day == 1 {
                            Text(date.formatted(.dateTime.month(.wide).year()))
                                .font(.title3.bold())
                                .accessibilityAddTraits(.isHeader)
                                .padding(.top, 8)
                        }
                        Button {
                            sheet = .day(date)
                        } label: {
                            DayRow(day: model.content.day(date, settings: model.settings), isToday: date == today)
                        }
                        .buttonStyle(.plain)
                    }
                    .id(date)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 680)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.top)
        .scrollPosition($listPosition, anchor: .top)
        .onAppear { listPosition.scrollTo(id: listTarget, anchor: .top) }
        .refreshable { await model.refresh(force: true) }
    }

    private var calendarGrid: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Button("Previous Month", systemImage: "chevron.left") {
                        gridMonth = gridMonth.addingMonths(-1)
                    }
                    .disabled(gridMonth == today.firstOfMonth)
                    Spacer()
                    Text(gridMonth.formatted(.dateTime.month(.wide).year()))
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Next Month", systemImage: "chevron.right") {
                        gridMonth = gridMonth.addingMonths(1)
                    }
                    .disabled(gridMonth == lastMonth)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)

                MonthGrid(month: gridMonth, today: today, content: model.content) { sheet = .day($0) }

                HStack(spacing: 6) {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Lunch listed")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 680)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await model.refresh(force: true) }
    }

    private func changeMode() {
        if mode == .list {
            gridMonth = (listPosition.viewID(type: SchoolDate.self) ?? listTarget).firstOfMonth
            mode = .grid
        } else {
            listTarget = gridMonth == today.firstOfMonth ? today : gridMonth
            mode = .list
        }
    }

    private func reveal(_ date: SchoolDate) {
        let target = min(max(date, today.firstOfMonth), lastMonth.monthDates.last ?? today)
        gridMonth = target.firstOfMonth
        listTarget = target
        if mode == .list { listPosition.scrollTo(id: target, anchor: .top) }
    }
}

private struct DayRow: View {
    let day: CalendarDay
    let isToday: Bool

    @ScaledMetric(relativeTo: .title2) private var dateWidth = 44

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
                if isToday { RoundedRectangle(cornerRadius: 10).fill(Color.bearGold) }
            }
            .foregroundStyle(isToday ? Color.bearForest : Color.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))

            VStack(alignment: .leading, spacing: 5) {
                if isToday { Text("Today").font(.caption.bold()).foregroundStyle(.secondary) }
                if let cycle = day.schedule.day { CycleLabel(day: cycle) }
                day.lunch.label
                    .font(day.lunch.lunch == nil ? .subheadline : .headline)
                    .foregroundStyle(day.lunch.lunch == nil ? .secondary : .primary)

                ForEach(day.specials) { special in
                    Text("\(special.name) · \(special.special)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 5)
                .accessibilityHidden(true)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 15))
        .accessibilityElement(children: .combine)
    }
}

private struct MonthGrid: View {
    let month: SchoolDate
    let today: SchoolDate
    let content: CalendarContent
    let select: (SchoolDate) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    @ScaledMetric(relativeTo: .caption) private var cellHeight = 61

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(SchoolDate.calendar.veryShortStandaloneWeekdaySymbols.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<(month.weekday - 1), id: \.self) { _ in
                Color.clear.frame(height: cellHeight)
            }
            ForEach(month.monthDates) { date in
                let day = content.day(date, settings: FamilySettings())
                Button { select(date) } label: {
                    VStack(spacing: 3) {
                        Text(date.day.formatted())
                            .font(.subheadline.bold().monospacedDigit())
                        if let cycle = day.schedule.day {
                            ViewThatFits(in: .horizontal) {
                                Text("Day \(cycle.rawValue)").fixedSize()
                                Text("D\(cycle.rawValue)")
                            }
                            .font(.caption2.weight(.semibold))
                        }
                        if day.lunch.lunch != nil {
                            Image(systemName: "fork.knife").font(.caption2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: max(44, cellHeight))
                    .foregroundStyle(date == today ? Color.bearForest : Color.primary)
                    .background {
                        RoundedRectangle(cornerRadius: 9)
                            .fill(date == today ? Color.bearGold : Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day())))
                .accessibilityValue(Text("\(day.schedule.label), \(day.lunch.label)"))
                .accessibilityHint(Text("Opens day details"))
            }
        }
    }
}
