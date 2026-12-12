import BearfeedCore
import SwiftUI

extension Color {
    static let bearForest = Color(red: 0.09, green: 0.20, blue: 0.17)
    static let bearGold = Color(red: 0.98, green: 0.79, blue: 0.43)
}

struct BearMascot: View {
    var body: some View {
        Image(.bear)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

struct CycleLabel: View {
    let day: CycleDay

    var body: some View {
        Text("Day \(day.rawValue)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.bearForest)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.bearGold, in: Capsule())
            .fixedSize()
    }
}

struct FavoriteMealLabel: View {
    let names: [String]

    var body: some View {
        Label("Favorite for \(names.formatted(.list(type: .and)))", systemImage: "star.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.bearForest)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.bearGold, in: RoundedRectangle(cornerRadius: 8))
    }
}

extension SchoolSpecial {
    var decoratedName: String {
        switch self {
        case .gym: "🏀 \(name)"
        case .music: "🎵 \(name)"
        case .spanish: "💬 \(name)"
        case .art: "🎨 \(name)"
        case .library: "📚 \(name)"
        case .custom: name
        }
    }
}

extension CalendarDay.LunchStatus {
    var label: Text {
        switch self {
        case .listed(let lunch): Text(lunch.title)
        case .notListed: Text("No lunch listed")
        case .unpublished: Text("Menu not published")
        case .unavailable: Text("Menu unavailable")
        }
    }
}

extension CalendarDay.ScheduleStatus {
    var label: Text {
        switch self {
        case .scheduled(let day): Text("Day \(day.rawValue)")
        case .unscheduled: Text("No cycle day")
        case .unavailable: Text("Day number unavailable")
        }
    }
}
