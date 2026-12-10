import GymCore
import SwiftUI

/// Continuous vertical months (first workout -> this month), Monday first. Workout days are filled circles with a
/// green check; today is outlined. Opens at the current month; tapping a workout day jumps History to it.
struct HistoryCalendarView: View {
    let workouts: [Workout]
    var onSelect: (Date) -> Void
    @Environment(\.dismiss) private var dismiss

    private let cal = Stats.calendar
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let days = Set(workouts.map { cal.startOfDay(for: $0.startedAt) })
        let today = cal.startOfDay(for: Date())
        NavigationStack {
            VStack(spacing: 0) {
                weekdayHeader
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(months(), id: \.self) { month in
                            monthView(month, workoutDays: days, today: today)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                }
                .defaultScrollAnchor(.bottom)
            }
            .background(Theme.bg)
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
    }

    private var weekdayHeader: some View {
        LazyVGrid(columns: columns) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                Text(d).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
                .padding(.leading, 6)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 40).id("lead\(i)") }
                ForEach(1...count, id: \.self) { day in
                    let date = cal.date(byAdding: .day, value: day - 1, to: month)!
                    dayCell(day, date: date, trained: workoutDays.contains(date), isToday: date == today,
                            isFuture: date > today)
                }
            }
        }
        .id(month)
    }

    @ViewBuilder
    private func dayCell(_ day: Int, date: Date, trained: Bool, isToday: Bool, isFuture: Bool) -> some View {
        let label = ZStack {
            // Strong: workout days are black discs, today is a white disc with dark digits.
            if trained { Circle().fill(Color.black).frame(width: 34, height: 34) }
            if isToday { Circle().fill(Theme.text).frame(width: 34, height: 34) }
            Text("\(day)")
                .font(.system(size: 15, weight: trained || isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? Theme.bg : isFuture ? Theme.textDim.opacity(0.5) : Theme.text)
            if trained {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.bg, Theme.good)
                    .offset(x: 12, y: -12)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())

        if trained {
            Button { onSelect(date) } label: { label }
                .buttonStyle(.plain)
                .accessibilityLabel("\(HistoryFmt.cardDate(date)), workout")
        } else {
            label.accessibilityLabel(HistoryFmt.cardDate(date))
        }
    }
}
