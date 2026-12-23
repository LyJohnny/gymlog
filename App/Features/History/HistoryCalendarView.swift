import GymCore
import SwiftUI

/// Continuous vertical months (first workout -> this month), Monday first. Workout days are filled circles with a
/// green check; today is outlined. Opens at the current month; tapping a workout day opens that day.
struct HistoryCalendarView: View {
    let workouts: [Workout]
    var onSelect: (Date) -> Void

    private let cal = Stats.calendar
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let days = Set(workouts.map { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(months(), id: \.self) { month in
                    monthView(month, workoutDays: days, today: today)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background { ScrollHomeAtBottom() }
        }
        .defaultScrollAnchor(.bottom)
        .safeAreaInset(edge: .top, spacing: 0) {
            weekdayHeader.background(Theme.bg, ignoresSafeAreaEdges: [])
        }
        .background(Theme.bg)
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: columns) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                Text(d).appFont(13, .semibold).foregroundStyle(Theme.textDim)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.cardBorder).frame(height: 1) }
    }

    /// Month starts from the first workout's month through the current month.
    private func months() -> [Date] {
        let now = cal.dateInterval(of: .month, for: Date())!.start
        let firstDate = workouts.last?.startedAt ?? Date()
        var m = cal.dateInterval(of: .month, for: min(firstDate, Date()))!.start
        var result: [Date] = []
        while m <= now {
            result.append(m)
            m = cal.date(byAdding: .month, value: 1, to: m)!
        }
        return result
    }

    private func monthView(_ month: Date, workoutDays: Set<Date>, today: Date) -> some View {
        let count = cal.range(of: .day, in: .month, for: month)!.count
        // Monday-first offset: weekday 2 (Mon) -> 0 ... 1 (Sun) -> 6.
        let lead = (cal.component(.weekday, from: month) + 5) % 7
        return VStack(alignment: .leading, spacing: 6) {
            Text(HistoryFmt.monthShort(month))
                .appFont(17, .semibold)
                .foregroundStyle(Theme.text)
                .padding(.leading, 6)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 40).id("lead\(i)") }
                ForEach(1...count, id: \.self) { day in
                    let date = cal.date(byAdding: .day, value: day - 1, to: month)!
                    DayCell(day: day, date: date, trained: workoutDays.contains(date), isToday: date == today,
                            isFuture: date > today, onSelect: onSelect)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
            }
        }
        .id(month)
    }
}

/// One day. Digits and disc grow with the text size as far as a seventh of the screen allows (accessibility 2).
private struct DayCell: View {
    let day: Int
    let date: Date
    let trained: Bool, isToday: Bool, isFuture: Bool
    var onSelect: (Date) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var scaledDisc: CGFloat = 34

    var body: some View {
        let disc = min(scaledDisc, 48)
        let label = ZStack {
            // Workout days are tinted discs, today is a light disc with dark digits.
            if trained { Circle().fill(Theme.accentTint).frame(width: disc, height: disc) }
            if isToday { Circle().fill(Theme.text).frame(width: disc, height: disc) }
            Text("\(day)")
                .appFont(15, trained || isToday ? .semibold : .regular)
                .fixedSize()
                .foregroundStyle(isToday ? Theme.bg : isFuture ? Theme.textDim.opacity(0.5) : Theme.text)
            if trained {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.bg, Theme.good)
                    .offset(x: disc * 0.35, y: -disc * 0.35)
            }
        }
        .frame(maxWidth: .infinity, minHeight: max(44, disc + 6))
        .contentShape(Rectangle())

        if trained {
            Button { onSelect(date) } label: { label }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(HistoryFmt.cardDate(date)), workout")
        } else {
            label.accessibilityLabel(HistoryFmt.cardDate(date))
        }
    }
}
