import BearfeedCore
import SwiftUI

extension Color {
    static let bearForest = Color(red: 0.09, green: 0.20, blue: 0.17)
    static let bearGold = Color(red: 0.98, green: 0.79, blue: 0.43)
}

struct BearMascot: View {
    var special: SchoolSpecial? = nil

    var body: some View {
        Image.bear(for: special)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

extension Image {
    static func bear(for special: SchoolSpecial?) -> Image {
        switch special {
        case .gym?: Image(.bearGym)
        case .music?: Image(.bearMusic)
        case .spanish?: Image(.bearSpanish)
        case .art?: Image(.bearArt)
        case .library?: Image(.bearLibrary)
        case .custom?, nil: Image(.bear)
        }
    }
}

extension WidgetDay.Period {
    var label: Text {
        switch self {
        case .today: Text("Today")
        case .nextSchoolDay: Text("Next school day")
        case .noUpcomingDay: Text("Next school day unavailable")
        }
    }
}

extension ChildSpecial {
    func label(showName: Bool) -> Text {
        showName ? Text("\(name) · \(activityNames)") : Text(activityNames)
    }
}

extension SchoolCalendarEvent {
    func label(on date: SchoolDate) -> Text {
        if date == startDate, let startTime { return Text("\(title) · \(startTime.formatted(Self.timeFormat))") }
        return Text(title)
    }

    static var timeFormat: Date.FormatStyle {
        var format = Date.FormatStyle(date: .omitted, time: .shortened)
        format.timeZone = SchoolDate.timeZone
        return format
    }
}

struct CycleLabel: View {
    let day: CycleDay
    var foregroundColor: Color = .bearForest
    var backgroundColor: Color = .bearGold

    var body: some View {
        Text("Day \(day.rawValue)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(backgroundColor, in: Capsule())
            .fixedSize()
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
