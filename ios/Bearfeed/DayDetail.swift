import BearfeedCore
import SwiftUI

struct DayDetail: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var headerHeight: CGFloat = 0
    @State private var detailsHeight: CGFloat = 0

    let day: CalendarDay
    let presentationHeight: CGFloat
    private let sectionSpacing: CGFloat = 12
    private var showsLunch: Bool { day.regularEvents.isEmpty || day.schedule.day != nil || day.lunch.lunch != nil }

    private var detents: Set<PresentationDetent> {
        let height = (headerHeight + sectionSpacing + detailsHeight).rounded(.up)
        guard verticalSizeClass != .compact, headerHeight > 0, detailsHeight > 0,
              height < presentationHeight / 2 else { return [.medium, .large] }
        return [.height(height)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headerHeight = $0 }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if day.showsSpecialsFirst {
                        specials
                        if showsLunch {
                            Divider()
                            lunchDetails
                        }
                    } else {
                        if showsLunch { lunchDetails }
                        if !day.specials.isEmpty {
                            if showsLunch { Divider() }
                            specials
                        }
                    }
                    if !day.regularEvents.isEmpty { schoolEvents }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { detailsHeight = $0 }
            }
            .contentMargins(.horizontal, 24, for: .scrollContent)
            .accessibilityIdentifier("school-day-details")
        }
        .presentationDetents(detents)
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
                } else if day.date.isWeekday && day.regularEvents.isEmpty {
                    day.schedule.label
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(day.notices) { notice in
                    notice.label(on: day.date).font(.subheadline.weight(.semibold))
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

    private var schoolEvents: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("School Events")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(day.regularEvents) { event in
                VStack(alignment: .leading, spacing: 4) {
                    event.label(on: day.date).font(.subheadline.weight(.semibold))
                    if let endTime = event.endTime, event.startDate == day.date {
                        Text("Ends at \(endTime.formatted(SchoolCalendarEvent.timeFormat))")
                            .foregroundStyle(.secondary)
                    }
                    if let location = event.location { Text(location).foregroundStyle(.secondary) }
                    if let description = event.description { Text(description) }
                    if let url = event.url, url.scheme == "https" { Link("PTO event details", destination: url) }
                }
                .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private var lunchDetails: some View {
        if let lunch = day.lunch.lunch {
            VStack(alignment: .leading, spacing: 10) {
                Text(lunch.title)
                    .font(day.showsSpecialsFirst ? .headline : .title2.bold())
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
                .font(day.showsSpecialsFirst ? .title2.bold() : .headline)
                .accessibilityAddTraits(.isHeader)

            ForEach(day.specials) { special in
                Group {
                    if day.showsChildNames {
                        LabeledContent(special.name, value: special.activityNames)
                    } else {
                        Text(special.activityNames)
                    }
                }
                .font(.subheadline)
            }
        }
    }
}
