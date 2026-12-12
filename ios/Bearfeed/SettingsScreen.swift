import BearfeedCore
import SwiftUI

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    let model: CalendarModel

    @State private var editedChild: ChildProfile?
    @State private var childToRemove: ChildProfile?
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        BearMascot().frame(width: 58, height: 54)
                        Text("Set each child’s specials and favorite meals.")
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
                            .environment(\.timeZone, SchoolDate.timeZone)
                            .environment(\.calendar, SchoolDate.calendar)
                    }
                } header: {
                    Text("Widget Rollover")
                } footer: {
                    Text("The widget looks ahead after the cutoff and on days off. Times are Eastern.")
                }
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

    private var cutoff: Binding<Date> {
        Binding {
            model.settings.cutoff(on: SchoolDate(id: "2026-01-15")!)
        } set: { time in
            let components = SchoolDate.calendar.dateComponents([.hour, .minute], from: time)
            guard let hour = components.hour, let minute = components.minute else { return }
            update {
                $0.cutoffHour = hour
                $0.cutoffMinute = minute
            }
        }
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
