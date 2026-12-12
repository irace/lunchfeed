import BearfeedCore
import SwiftUI

struct DayDetail: View {
    @Environment(\.dismiss) private var dismiss
    let day: CalendarDay

    var body: some View {
        NavigationStack {
            List {
                HStack(spacing: 14) {
                    BearMascot().frame(width: 72, height: 65)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.title3.bold())
                        if let cycle = day.schedule.day {
                            CycleLabel(day: cycle)
                        } else {
                            day.schedule.label.foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)

                Section("Lunch") {
                    day.lunch.label.font(.headline)
                    if let lunch = day.lunch.lunch {
                        if !lunch.sides.isEmpty {
                            LabeledContent("Sides", value: lunch.sides.joined(separator: ", "))
                        }
                        if !lunch.alt.isEmpty {
                            LabeledContent("Alternative", value: lunch.alt)
                        }
                        if !lunch.notes.isEmpty {
                            LabeledContent("Notes", value: lunch.notes.joined(separator: "\n"))
                        }
                    }
                }

                if !day.specials.isEmpty {
                    Section("Specials") {
                        ForEach(day.specials) { special in
                            LabeledContent(special.name, value: special.special)
                        }
                    }
                }
            }
            .navigationTitle("School Day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}
