import BearfeedCore
import SwiftUI
import UserNotifications

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.timeZone) private var timeZone
    let model: CalendarModel
    private let timePickerDate = SchoolDate(id: "2026-01-15")!

    @State private var editedChild: ChildProfile?
    @State private var childToRemove: ChildProfile?
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        BearMascot().frame(width: 58, height: 54)
                        Text("Set each child’s grade, specials, and favorite meals.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(model.settings.children) { child in
                        Button {
                            editedChild = child
                        } label: {
                            HStack {
                                Text(child.name)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) { childToRemove = child }
                        }
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) { childToRemove = child }
                        }
                    }
                    Button("Add Child", systemImage: "plus") { editedChild = ChildProfile() }
                } header: {
                    Text("Children")
                }

                Section {
                    Toggle("Show next school day", isOn: Binding {
                        model.settings.rolloverEnabled
                    } set: { enabled in
                        update { $0.rolloverEnabled = enabled }
                    })
                    if model.settings.rolloverEnabled {
                        DatePicker("Switch at", selection: cutoff, displayedComponents: .hourAndMinute)
                            .environment(\.calendar, pickerCalendar)
                    }
                } header: {
                    Text("School Day Rollover")
                } footer: {
                    Text("The weekday header and widgets switch to the next school day at this time. Widgets also look ahead on days off.")
                }

                Section {
                    Picker("Show First", selection: Binding {
                        model.settings.dayDisplayPriority
                    } set: { priority in
                        update { $0.dayDisplayPriority = priority }
                    }) {
                        Text("Lunch").tag(DayDisplayPriority.lunch)
                        Text("Specials").tag(DayDisplayPriority.specials)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("day-display-priority")
                } footer: {
                    Text("Applies to the calendar and Home Screen widgets.")
                }

                Section {
                    NavigationLink("School Calendar") { schoolCalendarSettings }
                }

                favoriteMealReminders
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .sheet(item: $editedChild) { child in
                ChildEditor(child: child, isNew: !model.settings.children.contains { $0.id == child.id }) {
                    try model.update(settings(saving: $0))
                }
            }
            .confirmationDialog("Remove Child", isPresented: Binding {
                childToRemove != nil
            } set: { showing in
                if !showing { childToRemove = nil }
            }, titleVisibility: .visible, presenting: childToRemove) { child in
                Button("Remove", role: .destructive) {
                    update { $0.children.removeAll { $0.id == child.id } }
                }
            } message: { child in
                Text("Remove \(child.name) and their settings?")
            }
            .alert("Couldn’t Save Settings", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
        }
    }

    private var schoolCalendarSettings: some View {
        Form {
            if let calendar = model.content.schoolCalendar {
                Section("Show on calendar") {
                    ForEach(calendar.categories) { category in
                        HStack {
                            NavigationLink {
                                SchoolCalendarCategoryEvents(category: category, model: model)
                            } label: {
                                Text(category.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityIdentifier("school-category-events-\(category.id)")

                            Toggle("Show \(category.name) on calendar", isOn: Binding {
                                model.settings.schoolCalendarVisibility[category.id] ?? category.defaultVisible
                            } set: { visible in
                                update { $0.schoolCalendarVisibility[category.id] = visible }
                            })
                            .labelsHidden()
                            .accessibilityIdentifier("school-category-\(category.id)")
                        }
                    }
                }
            } else {
                Text("School calendar unavailable").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("School Calendar")
    }

    private var pickerCalendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return calendar
    }

    private var cutoff: Binding<Date> {
        Binding {
            model.settings.cutoff(on: timePickerDate, in: timeZone)
        } set: { time in
            let components = pickerCalendar.dateComponents([.hour, .minute], from: time)
            guard let hour = components.hour, let minute = components.minute else { return }
            update {
                $0.cutoffHour = hour
                $0.cutoffMinute = minute
            }
        }
    }

    private var favoriteMealReminders: some View {
        let notifications = model.favoriteMealNotifications
        return Section {
            Toggle("Remind me about favorites", isOn: Binding {
                model.settings.favoriteMealReminders.enabled
            } set: { enabled in
                update { $0.favoriteMealReminders.enabled = enabled }
                if enabled, model.settings.favoriteMealReminders.enabled, notifications.authorization == .notDetermined {
                    requestNotificationPermission()
                }
            })
            if model.settings.favoriteMealReminders.enabled {
                DatePicker("Send at", selection: reminderTime, displayedComponents: .hourAndMinute)
                    .environment(\.calendar, pickerCalendar)

                switch notifications.authorization {
                case .notDetermined:
                    Button("Allow Notifications", action: requestNotificationPermission)
                        .disabled(notifications.requestingPermission)
                    if notifications.permissionFailed {
                        Text("Couldn’t request notification permission. Try again.")
                            .foregroundStyle(.secondary)
                    }
                case .denied:
                    Button("Open Notification Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                default:
                    if let next = notifications.nextReminder {
                        LabeledContent("Next reminder", value: next.formatted(reminderDateFormat))
                    }
                    if notifications.schedulingFailed {
                        Button("Retry scheduling reminders", action: model.updateFavoriteMealNotifications)
                    }
                }
            }
        } header: {
            Text("Favorite Meal Reminders")
        } footer: {
            Text("Get one notification the evening before a favorite meal.")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            model.settings.favoriteMealReminders.time(on: timePickerDate, in: timeZone)
        } set: { time in
            let components = pickerCalendar.dateComponents([.hour, .minute], from: time)
            guard let hour = components.hour, let minute = components.minute else { return }
            update {
                $0.favoriteMealReminders.hour = hour
                $0.favoriteMealReminders.minute = minute
            }
        }
    }

    private var reminderDateFormat: Date.FormatStyle {
        var format = Date.FormatStyle(date: .abbreviated, time: .shortened)
        format.timeZone = timeZone
        return format
    }

    private func requestNotificationPermission() {
        Task { await model.requestFavoriteMealNotificationPermission() }
    }

    private func settings(saving child: ChildProfile) -> FamilySettings {
        var settings = model.settings
        if let index = settings.children.firstIndex(where: { $0.id == child.id }) {
            settings.children[index] = child
        } else {
            settings.children.append(child)
        }
        return settings
    }

    private func update(_ change: (inout FamilySettings) -> Void) {
        var settings = model.settings
        change(&settings)
        do { try model.update(settings) }
        catch { saveFailed = true }
    }
}

private struct SchoolCalendarCategoryEvents: View {
    let category: SchoolCalendarCategory
    let model: CalendarModel

    var body: some View {
        let events = model.content.schoolCalendar?.events.filter { $0.categoryId == category.id } ?? []
        let today = SchoolDate(CalendarModel.now)
        let upcoming = events.filter { $0.endDateExclusive > today }
        let past = events.filter { $0.endDateExclusive <= today }

        List {
            if !upcoming.isEmpty {
                Section("Upcoming") {
                    ForEach(upcoming, content: eventRow)
                }
            }
            if !past.isEmpty {
                Section("Past") {
                    ForEach(past.reversed(), content: eventRow)
                }
            }
        }
        .overlay {
            if events.isEmpty {
                ContentUnavailableView("No Events in This Category", systemImage: "calendar")
            }
        }
        .navigationTitle(category.name)
    }

    private func eventRow(_ event: SchoolCalendarEvent) -> some View {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day().year()
        let start = event.startDate.formatted(format)
        let lastDate = event.endDateExclusive.addingDays(-1)
        let dates = lastDate == event.startDate ? start : "\(start) – \(lastDate.formatted(format))"

        return VStack(alignment: .leading, spacing: 4) {
            Text(event.title)
            Text(dates).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("school-category-event-\(event.id)")
    }
}

private struct ChildEditor: View {
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    let save: (ChildProfile) throws -> Void
    private let legacySpecials: [Int: [SchoolSpecial]]
    @State var child: ChildProfile
    @State private var favoriteDraft = ""
    @State private var saveFailed = false

    init(child: ChildProfile, isNew: Bool, save: @escaping (ChildProfile) throws -> Void) {
        _child = State(initialValue: child)
        self.isNew = isNew
        self.save = save
        legacySpecials = child.specials.mapValues { $0.filter { !SchoolSpecial.choices.contains($0) } }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nickname", text: $child.name)
                    .textContentType(.nickname)
                Picker("Grade", selection: $child.grade) {
                    Text("Not set").tag(nil as SchoolGrade?)
                    ForEach(SchoolGrade.allCases, id: \.self) { grade in
                        Text(grade == .kindergarten ? "Kindergarten" : "Grade \(grade.rawValue)")
                            .tag(Optional(grade))
                    }
                }
                .accessibilityIdentifier("child-grade-picker")

                Section("Specials") {
                    ForEach(CycleDay.allCases) { day in
                        specialsMenu(for: day)
                    }
                }
                Section {
                    ForEach(child.favoriteMeals, id: \.self) { favorite in
                        Text(favorite)
                    }
                    .onDelete { child.favoriteMeals.remove(atOffsets: $0) }

                    HStack {
                        TextField("Add a favorite meal", text: $favoriteDraft)
                            .onSubmit(addFavorite)
                        Button("Add Favorite", systemImage: "plus.circle.fill", action: addFavorite)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .disabled(newFavorite == nil)
                    }
                } header: {
                    Text("Favorite Meals")
                } footer: {
                    Text("Enter a meal name or part of one, like Pizza. Matches can come from the main meal or the alternative.")
                }
            }
            .navigationTitle(isNew ? "Add Child" : "Edit Child")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { saveProfile() }
                        .disabled(child.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Couldn’t Save Child", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again in a moment.")
            }
        }
    }

    private func specialsMenu(for day: CycleDay) -> some View {
        let choices = SchoolSpecial.choices + (legacySpecials[day.rawValue] ?? [])
        let selected = child.specials[day.rawValue] ?? []
        return Menu {
            ForEach(choices) { special in
                Toggle(special.decoratedName, isOn: Binding {
                    child.specials[day.rawValue]?.contains(special) ?? false
                } set: { enabled in
                    var selections = Set(child.specials[day.rawValue] ?? [])
                    if enabled { selections.insert(special) } else { selections.remove(special) }
                    child.specials[day.rawValue] = choices.filter(selections.contains)
                })
                .menuActionDismissBehavior(.disabled)
            }
        } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    if selected.isEmpty {
                        Text("None")
                    } else {
                        Text(selected.map(\.name).joined(separator: ", "))
                            .multilineTextAlignment(.trailing)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
            } label: {
                Text("Day \(day.rawValue)")
                    .foregroundStyle(.primary)
            }
        }
        .menuOrder(.fixed)
        .accessibilityIdentifier("specials-day-\(day.rawValue)")
    }

    private var newFavorite: String? {
        let phrase = favoriteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty, !child.favoriteMeals.contains(where: {
            $0.compare(phrase, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else { return nil }
        return phrase
    }

    private func addFavorite() {
        guard let newFavorite else { return }
        child.favoriteMeals.append(newFavorite)
        favoriteDraft = ""
    }

    private func saveProfile() {
        var profile = child
        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.specials = profile.specials.filter { !$0.value.isEmpty }
        if let newFavorite { profile.favoriteMeals.append(newFavorite) }
        do {
            try save(profile)
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
