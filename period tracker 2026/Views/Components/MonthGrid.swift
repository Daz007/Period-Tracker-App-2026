import SwiftUI

/// How a single day should read. Kept separate from the view so the calendar
/// can be restyled (or replaced) without touching cycle logic.
enum DayMark: Equatable {
    case none
    case logged            // a period the user recorded
    case predicted         // a period we expect
    case fertile
}

/// A month of days. Presentation only — it knows nothing about cycles, just
/// how to draw a mark and report a tap.
struct MonthGrid: View {
    let month: Date
    let calendar: Calendar
    let mark: (Date) -> DayMark
    let onSelect: (Date) -> Void

    private var days: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let dates = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        return Array(repeating: nil, count: leading) + dates.map { Optional($0) }
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])
    }

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            HStack {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Color.inkSoft)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.xs), count: 7), spacing: Theme.Space.xs) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayCell(
                            date: day,
                            mark: mark(day),
                            isToday: calendar.isDateInToday(day),
                            isFuture: day > calendar.startOfDay(for: .now)
                        )
                        .onTapGesture { onSelect(day) }
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }
    }
}

private struct DayCell: View {
    let date: Date
    let mark: DayMark
    let isToday: Bool
    let isFuture: Bool

    private var dayNumber: String {
        String(Calendar.current.component(.day, from: date))
    }

    var body: some View {
        ZStack {
            background
            Text(dayNumber)
                .font(.system(.footnote, design: .serif))
                .foregroundStyle(foreground)
        }
        .frame(height: 44)
        .overlay(alignment: .bottom) {
            // A shape cue as well as a color one, so the calendar is readable
            // without color vision and at a glance from across a table.
            if mark == .fertile {
                Circle()
                    .fill(Theme.Color.fertile)
                    .frame(width: 4, height: 4)
                    .padding(.bottom, 5)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isToday ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var background: some View {
        switch mark {
        case .logged:
            Circle().fill(Theme.Color.flow)
        case .predicted:
            Circle().strokeBorder(Theme.Color.flow.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        case .fertile, .none:
            if isToday {
                Circle().fill(Theme.Color.neutral)
            } else {
                Color.clear
            }
        }
    }

    private var foreground: Color {
        switch mark {
        case .logged: .white
        default: isFuture ? Theme.Color.inkSoft : Theme.Color.ink
        }
    }

    private var accessibilityLabel: Text {
        let day = Text(date, format: .dateTime.month(.wide).day())
        switch mark {
        case .logged: return day + Text(", ") + Text("a11y.day.logged")
        case .predicted: return day + Text(", ") + Text("a11y.day.predicted")
        case .fertile: return day + Text(", ") + Text("a11y.day.fertile")
        case .none: return day
        }
    }
}
