import BearfeedCore
import SwiftUI
import WidgetKit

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
    @State private var now = CalendarModel.now
    @State private var timeZone = TimeZone.current
    @State private var listPosition = ScrollPosition(idType: SchoolDate.self)
    @State private var showUnpublishedMonths = false
    @State private var searchText = ""
    @State private var searchPresented = false
    @FocusState private var searchFocused: Bool
    @State private var sheet: Sheet?
    @State private var presentationHeight: CGFloat = 0

    private var today: SchoolDate { SchoolDate(now, in: timeZone) }
    private var searchQuery: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var publishedMonths: Set<String> { model.content.menu?.publishedMonths ?? [] }
    private var scrollAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.4) }

    private var nextMidnight: Date? {
        scenePhase == .active ? today.addingDays(1).start(in: timeZone) : nil
    }

    private var nextHeaderCutoff: Date? {
        guard scenePhase == .active, today.isWeekday, model.settings.rolloverEnabled else { return nil }
        let cutoff = model.settings.cutoff(on: today, in: timeZone)
        return cutoff > now ? cutoff : nil
    }

    private var months: [SchoolDate] {
        let lastMonth = max(model.content.lastMonth(from: today, settings: model.settings), today.weekdayOnOrAfter.firstOfMonth)
        var months = [today.firstOfMonth]
        while let last = months.last, last < lastMonth {
            months.append(last.addingMonths(1))
        }
        return months
    }

    private var visibleDates: [SchoolDate] {
        let published = publishedMonths
        return months.filter { showUnpublishedMonths || published.contains($0.monthKey) }
            .flatMap(\.monthDates).filter { date in
                date.isWeekday || !model.content.schoolEvents(on: date, settings: model.settings).isEmpty
            }
    }

    private var refreshError: LocalizedStringKey? {
        switch (model.menuFailed, model.scheduleFailed, model.schoolCalendarFailed) {
        case (false, false, false): nil
        case (true, false, false):
            model.lastRefreshWasRetry ? "Still couldn’t update the lunch menu." : "Couldn’t update the lunch menu."
        case (false, true, false):
            model.lastRefreshWasRetry ? "Still couldn’t update the day schedule." : "Couldn’t update the day schedule."
        case (false, false, true):
            model.lastRefreshWasRetry ? "Still couldn’t update the school calendar." : "Couldn’t update the school calendar."
        default:
            model.lastRefreshWasRetry ? "Still couldn’t update school days." : "Couldn’t update school days."
        }
    }

    var body: some View {
        NavigationStack {
            searchableCalendar
                .navigationTitle("Bearfeed")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today", action: revealToday)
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
        .environment(\.timeZone, timeZone)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { presentationHeight = $0 }
        .onChange(of: model.settings) { now = CalendarModel.now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            updateClock()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            updateClock()
            Task { await model.refresh() }
        }
        .task(id: nextMidnight) {
            guard let midnight = nextMidnight else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, midnight.timeIntervalSince(CalendarModel.now))))
            } catch { return }
            guard !Task.isCancelled else { return }
            now = max(midnight, CalendarModel.now)
            Task { await model.refresh() }
        }
        .task(id: nextHeaderCutoff) {
            guard let cutoff = nextHeaderCutoff else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, cutoff.timeIntervalSince(CalendarModel.now))))
            } catch { return }
            guard !Task.isCancelled else { return }
            now = max(cutoff, CalendarModel.now)
        }
        .onOpenURL { url in
            guard let date = SchoolDate(widgetURL: url) else { return }
            endSearch()
            reveal(date)
            sheet = .day(date)
        }
    }

    @ViewBuilder
    private var searchableCalendar: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iPadOS places its system search field in the navigation bar.
            calendarContent.safeAreaBar(edge: .bottom, spacing: 0) { tabletSearchBar }
        } else {
            calendarContent
                .toolbar { DefaultToolbarItem(kind: .search, placement: .bottomBar) }
                .searchable(text: $searchText, isPresented: $searchPresented, placement: .toolbar,
                            prompt: "Search lunch, specials, and events")
                .searchFocused($searchFocused)
        }
    }

    private var calendarContent: some View {
        VStack(spacing: 0) {
            statusBarTapHandler
            schoolHeader
            if let refreshError {
                refreshStatus(refreshError)
            } else if model.refreshing && model.content.menu == nil && model.content.schedule == nil
                        && model.content.schoolCalendar == nil {
                ProgressView("Loading school days…")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 10)
            }
            schoolDays
        }
        .opacity(searchQuery.isEmpty ? 1 : 0)
        .accessibilityHidden(!searchQuery.isEmpty)
        .allowsHitTesting(searchQuery.isEmpty)
        .overlay {
            if !searchQuery.isEmpty { searchResults }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func updateClock() {
        let currentTimeZone = TimeZone.current
        if timeZone != currentTimeZone {
            timeZone = currentTimeZone
            WidgetCenter.shared.reloadTimelines(ofKind: FeedStore.widgetKind)
        }
        now = CalendarModel.now
        model.updateFavoriteMealNotifications()
    }

    private var statusBarTapHandler: some View {
        StatusBarScrollHandler(enabled: sheet == nil && !searchPresented && searchText.isEmpty && !searchFocused,
                               action: revealToday)
            .frame(height: 0)
            .accessibilityHidden(true)
    }

    private var schoolHeader: some View {
        Group {
            if today.isWeekday, model.content.menu != nil || model.content.schedule != nil {
                SchoolDayHeader(summary: model.content.widgetDay(at: now, settings: model.settings, in: timeZone))
                    .padding(16)
            } else {
                compactSchoolHeader
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 680)
        .background(Color.bearForest, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("school-header")
    }

    private var compactSchoolHeader: some View {
        HStack(spacing: 12) {
            BearMascot().frame(width: 67, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text("Osborn Elementary")
                    .font(.headline)
                Text(today.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline)
                    .foregroundStyle(Color.bearGold)
            }
            Spacer(minLength: 0)
        }
    }

    private func refreshStatus(_ message: LocalizedStringKey) -> some View {
        HStack {
            if model.refreshing {
                ProgressView("Refreshing school days…")
                    .controlSize(.small)
                    .accessibilityIdentifier("school-refresh-progress")
            } else {
                Text(message)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await model.refresh(force: true) }
                } label: {
                    Text("Retry")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .font(.footnote)
        .frame(maxWidth: 680, minHeight: 44, alignment: .leading)
        .padding(.horizontal)
    }

    private var schoolDays: some View {
        let dates = visibleDates
        let published = publishedMonths
        let hasFeedStatus = model.content.menu != nil || model.content.schedule != nil
            || model.content.schoolCalendar != nil || refreshError != nil
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(dates.enumerated()), id: \.element) { index, date in
                    VStack(alignment: .leading, spacing: 8) {
                        let monday = date.mondayOfWeek
                        if index == 0 || dates[index - 1].mondayOfWeek != monday {
                            weekDivider(for: monday)
                        }
                        schoolDayRow(for: date)
                    }
                    .id(date)
                }
                if hasFeedStatus, let firstUnpublished = months.first(where: { !published.contains($0.monthKey) }) {
                    if dates.isEmpty {
                        Text("No published menus for these dates.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    Button(showUnpublishedMonths ? "Show fewer months" : "Show more months",
                           systemImage: showUnpublishedMonths ? "chevron.up" : "chevron.down") {
                        withAnimation(scrollAnimation) {
                            showUnpublishedMonths.toggle()
                            if showUnpublishedMonths {
                                reveal(dates.isEmpty ? today : firstUnpublished)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 680)
            .padding(.horizontal, 16)
            .background {
                DisableNativeScrollToTop()
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
        }
        .contentMargins(.vertical, 8, for: .scrollContent)
        .defaultScrollAnchor(.top)
        .scrollPosition($listPosition, anchor: .top)
        .accessibilityIdentifier("school-calendar")
        .onChange(of: dates.isEmpty, initial: true) { _, empty in
            if !empty && !showUnpublishedMonths { reveal(today) }
        }
        .refreshable { await model.refresh(force: true) }
    }

    private var tabletSearchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search lunch, specials, and events", text: $searchText)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { searchFocused = false }
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("school-search-field")
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Label("Clear search", systemImage: "xmark.circle.fill")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(minHeight: 48)
            .glassEffect(.regular.interactive(), in: .capsule)

            if searchFocused || !searchText.isEmpty {
                Button("Close search", systemImage: "xmark", action: endSearch)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func endSearch() {
        searchFocused = false
        searchPresented = false
        searchText = ""
    }

    @ViewBuilder
    private var searchResults: some View {
        let results = model.content.search(searchQuery, settings: model.settings)
        if results.isEmpty {
            ContentUnavailableView.search(text: searchQuery)
                .accessibilityIdentifier("school-search-empty")
        } else {
            let upcoming = results.filter { $0.date >= today }
            let past = results.prefix { $0.date < today }.reversed()
            List {
                if !upcoming.isEmpty {
                    Section("Upcoming") {
                        ForEach(upcoming, content: searchResultRow)
                    }
                }
                if !past.isEmpty {
                    Section("Past") {
                        ForEach(past, content: searchResultRow)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func searchResultRow(_ result: CalendarSearchResult) -> some View {
        Button {
            searchFocused = false
            sheet = .day(result.date)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(result.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                    .font(.headline)
                ForEach(result.matches, id: \.self) { match in
                    Text(match).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("school-search-result-\(result.date.id)")
    }

    private func schoolDayRow(for date: SchoolDate) -> some View {
        let day = model.content.day(date, settings: model.settings)
        let row = DayRow(day: day, today: today)
        return Group {
            if day.regularEvents.isEmpty && ((day.lunch == .notListed && !day.showsSpecialsFirst)
                                             || (day.isSchoolClosed && day.lunch.lunch == nil)) {
                row
            } else {
                Button { sheet = .day(date) } label: { row }
                    .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("school-day-\(date.id)")
        .accessibilityValue(day.favoriteChildren.isEmpty ? Text("") : Text("Favorite meal"))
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

    private func revealToday() {
        endSearch()
        withAnimation(scrollAnimation) { reveal(today) }
    }

    private func reveal(_ date: SchoolDate) {
        let dates = visibleDates
        guard let target = dates.first(where: { $0 >= date }) ?? dates.last else { return }
        listPosition.scrollTo(id: target, anchor: .top)
    }
}

private struct StatusBarScrollHandler: UIViewRepresentable {
    let enabled: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.delegate = context.coordinator
        view.accessibilityElementsHidden = true
        view.contentInsetAdjustmentBehavior = .never
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.topEdgeEffect.isHidden = true
        // An offset lets UIKit deliver the tap even when the visible list is at the top.
        view.contentSize = CGSize(width: 1, height: 2)
        view.contentOffset.y = 1
        return view
    }

    func updateUIView(_ view: UIScrollView, context: Context) {
        context.coordinator.action = action
        view.scrollsToTop = enabled
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var action: (() -> Void)?

        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            action?()
            return false
        }
    }
}

private struct DisableNativeScrollToTop: UIViewRepresentable {
    func makeUIView(context: Context) -> ScrollViewProbe { ScrollViewProbe() }
    func updateUIView(_ probe: ScrollViewProbe, context: Context) { probe.connect() }
    static func dismantleUIView(_ probe: ScrollViewProbe, coordinator: Void) { probe.disconnect() }

    final class ScrollViewProbe: UIView {
        private weak var scrollView: UIScrollView?
        private var originallyScrolledToTop = true

        override func didMoveToWindow() {
            super.didMoveToWindow()
            connect()
        }

        func connect() {
            var ancestor = window == nil ? nil : superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            let view = ancestor as? UIScrollView
            if view !== scrollView {
                disconnect()
                scrollView = view
                originallyScrolledToTop = view?.scrollsToTop ?? true
            }
            view?.scrollsToTop = false
        }

        func disconnect() {
            scrollView?.scrollsToTop = originallyScrolledToTop
            scrollView = nil
        }
    }
}

private struct SchoolDayHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let summary: WidgetDay

    private var day: CalendarDay { summary.day }
    private let visibleSpecialCount = 2

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    dateHeading
                    Spacer(minLength: 8)
                    artwork(size: 76)
                }
                lunchAndSpecials
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    dateHeading
                    lunchAndSpecials
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                artwork(size: 116)
            }
        }
    }

    private var dateHeading: some View {
        VStack(alignment: .leading, spacing: 3) {
            summary.period.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.bearGold)
            Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var lunchAndSpecials: some View {
        VStack(alignment: .leading, spacing: 5) {
            if day.showsSpecialsFirst {
                specials
                lunch
            } else {
                lunch
                specials
            }
        }
        .font(.subheadline)
    }

    private var lunch: some View {
        day.lunch.label
            .font(day.showsSpecialsFirst ? .subheadline : .title2.bold())
            .foregroundStyle(day.showsSpecialsFirst ? .white.opacity(0.85) : .white)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var specials: some View {
        ForEach(day.specials.prefix(visibleSpecialCount)) { special in
            special.label(showName: day.showsChildNames)
                .font(day.showsSpecialsFirst ? .headline : .subheadline)
        }
        if day.specials.count > visibleSpecialCount {
            Text("+\(day.specials.count - visibleSpecialCount) more")
        }
    }

    private func artwork(size: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let cycle = day.schedule.day { CycleLabel(day: cycle) }
            BearMascot(special: day.widgetSpecial)
                .frame(width: size, height: size)
        }
    }
}

private struct DayRow: View {
    let day: CalendarDay
    let today: SchoolDate

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var dateWidth = 44
    @ScaledMetric(relativeTo: .subheadline) private var eventIconSize = 15
    private let visibleEventCount = 2
    private var isToday: Bool { day.date == today }
    private var isMuted: Bool {
        day.date < today || (day.lunch == .notListed && day.schedule.day == nil && day.events.isEmpty)
    }
    private var highlightsToday: Bool { isToday && !isMuted }
    private var isDark: Bool { colorScheme == .dark }
    private var favoriteStarColor: Color {
        isDark ? Color.bearGold.opacity(0.25) : Color(red: 0.69, green: 0.39, blue: 0.10).opacity(0.20)
    }
    private var showsLunch: Bool {
        day.lunch.lunch != nil || (!day.isSchoolClosed && (day.regularEvents.isEmpty || day.schedule.day != nil))
    }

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
                ForEach(day.notices) { notice in
                    Label {
                        notice.label(on: day.date)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(isMuted ? Color.secondary : Color(uiColor: .systemRed))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isMuted ? .secondary : .primary)
                }
                if day.showsSpecialsFirst {
                    contentWithCycle { specials }
                    if showsLunch { meal }
                } else {
                    contentWithCycle(hasContent: showsLunch) { meal }
                    if !day.specials.isEmpty { specials }
                }

                let events = day.regularEvents
                if !events.isEmpty {
                    eventPreview(events)
                        .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background { rowBackground.opacity(isMuted ? 0.45 : 1) }
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func contentWithCycle<Content: View>(hasContent: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        if let cycle = day.schedule.day {
            let badge = CycleLabel(day: cycle).opacity(isMuted ? 0.65 : 1)
            if hasContent && !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    content()
                    Spacer(minLength: 0)
                    badge
                }
            } else {
                badge
                if hasContent { content() }
            }
        } else if hasContent {
            content()
        }
    }

    private var specials: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(day.specials) { special in
                let activities = special.activities.map(\.decoratedName).joined(separator: "  ")
                let label = day.showsChildNames ? Text("\(special.name) · \(activities)") : Text(activities)
                let spokenLabel = day.showsChildNames
                    ? Text("\(special.name), \(special.activityNames)") : Text(special.activityNames)
                label
                    .font(day.showsSpecialsFirst ? .headline : .subheadline)
                    .foregroundStyle(day.showsSpecialsFirst && !isMuted ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(spokenLabel)
            }
        }
    }

    private var meal: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if !day.favoriteChildren.isEmpty {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(isDark ? Color.bearGold : Color(red: 0.53, green: 0.33, blue: 0.05))
                    .accessibilityHidden(true)
            }
            day.lunch.label
                .font(day.lunch.lunch == nil || day.showsSpecialsFirst ? .subheadline : .headline)
                .foregroundStyle(day.lunch.lunch == nil || day.showsSpecialsFirst || isMuted ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func eventPreview(_ events: [SchoolCalendarEvent]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "calendar")
                .font(.system(size: eventIconSize, weight: .semibold))
                .foregroundStyle(isMuted ? Color.secondary
                                 : isDark ? Color(red: 0.50, green: 0.84, blue: 0.78) : Color.bearForest)
                .accessibilityLabel("School events")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(events.prefix(visibleEventCount)) { event in
                    event.label(on: day.date)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(isMuted ? .secondary : .primary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if events.count > visibleEventCount {
                    Text("+\(events.count - visibleEventCount) more")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color(uiColor: .systemTeal).opacity(isMuted ? 0.07 : 0.13),
                    in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var rowBackground: some View {
        if !day.notices.isEmpty {
            let red = Color(red: 0.93, green: 0.30, blue: 0.36)
            highlightedBackground(tint: red, symbol: day.isSchoolClosed ? "calendar" : "clock.fill",
                                  symbolColor: red.opacity(isDark ? 0.32 : 0.23))
        } else if !day.favoriteChildren.isEmpty {
            highlightedBackground(tint: .bearGold, symbol: "star.fill", symbolColor: favoriteStarColor)
        } else {
            RoundedRectangle(cornerRadius: 15)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        }
    }

    private func highlightedBackground(tint: Color, symbol: String, symbolColor: Color) -> some View {
        LinearGradient(
            colors: [tint.opacity(isDark ? 0.12 : 0.28), tint.opacity(isDark ? 0.29 : 0.53)],
            startPoint: .leading,
            endPoint: .trailing
        )
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .overlay(alignment: .trailing) {
            Image(systemName: symbol)
                .font(.system(size: 76))
                .rotationEffect(.degrees(-16))
                .offset(x: 11, y: 9)
                .foregroundStyle(symbolColor)
        }
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .accessibilityHidden(true)
    }
}
