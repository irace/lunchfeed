import BearfeedCore
import SwiftUI

struct DayDetail: View {
    @Environment(\.dismiss) private var dismiss
    let day: CalendarDay

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    lunchDetails
                    if !day.specials.isEmpty {
                        Divider()
                        specials
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentMargins(.horizontal, 24, for: .scrollContent)
            .contentMargins(.bottom, 16, for: .scrollContent)
            .accessibilityIdentifier("school-day-details")
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if let cycle = day.schedule.day {
                    CycleLabel(day: cycle)
                } else {
                    day.schedule.label
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
        }
    }

    @ViewBuilder
    private var lunchDetails: some View {
        if let lunch = day.lunch.lunch {
            VStack(alignment: .leading, spacing: 10) {
                Text(lunch.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                if !lunch.sides.isEmpty {
                    menuDetail("Sides", value: lunch.sides.joined(separator: ", "))
                }
                if !lunch.alt.isEmpty {
                    menuDetail("Alternative", value: lunch.alt)
                }
                if !lunch.notes.isEmpty {
                    menuDetail("Notes", value: lunch.notes.joined(separator: "\n"))
                }
            }
        } else {
            day.lunch.label.foregroundStyle(.secondary)
        }
    }

    private func menuDetail(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private var specials: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Specials")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            ForEach(day.specials) { special in
                LabeledContent(special.name, value: special.special)
                    .font(.subheadline)
            }
        }
    }
}
