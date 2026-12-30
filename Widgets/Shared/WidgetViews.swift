import GymCore
import SwiftUI

// Home / lock screen widget faces. Shared with the app so the DEBUG gallery renders the same views.

/// Small "This week": gym days vs goal ring + streak.
struct ThisWeekView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("This week").font(.caption.bold()).foregroundStyle(WidgetColors.textDim)
            ZStack {
                Circle().stroke(WidgetColors.accentTint, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: min(1, Double(snapshot.daysThisWeek) / Double(snapshot.weeklyGoal)))
                    .stroke(snapshot.daysThisWeek >= snapshot.weeklyGoal ? WidgetColors.good : WidgetColors.accent,
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(snapshot.daysThisWeek)").font(.title.bold()).foregroundStyle(WidgetColors.text)
                    Text("of \(snapshot.weeklyGoal) days").font(.caption2).foregroundStyle(WidgetColors.textDim)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            if snapshot.weekStreak > 0 {
                Label("\(snapshot.weekStreak) wk streak", systemImage: "flame.fill")
                    .font(.caption.bold())
                    .foregroundStyle(WidgetColors.streak)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Medium "Last gym day + up next".
struct LastDayView: View {
    let snapshot: WidgetSnapshot
    var now = Date()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Last gym day").font(.caption.bold()).foregroundStyle(WidgetColors.textDim)
                if let day = snapshot.lastDay {
                    Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.headline).foregroundStyle(WidgetColors.text)
                    Text("\(Fmt.duration(day.duration)) · \(Fmt.weight(day.volume)) lb")
                        .font(.caption).foregroundStyle(WidgetColors.textDim)
                    ForEach(day.workoutNames.prefix(3), id: \.self) { name in
                        Text(name).font(.caption).foregroundStyle(WidgetColors.accent).lineLimit(1)
                    }
                    if day.workoutNames.count > 3 {
                        Text("+\(day.workoutNames.count - 3) more").font(.caption2).foregroundStyle(WidgetColors.textDim)
                    }
                } else {
                    Text("No workouts yet").font(.subheadline).foregroundStyle(WidgetColors.text)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text("Up next").font(.caption.bold()).foregroundStyle(WidgetColors.textDim)
                ForEach(snapshot.upNext, id: \.name) { t in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.name).font(.subheadline.bold()).foregroundStyle(WidgetColors.text).lineLimit(2)
                        Text(t.lastPerformedAt.map { Fmt.relative($0, now: now) } ?? "Never")
                            .font(.caption2).foregroundStyle(WidgetColors.textDim)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Current month, Monday first, workout days filled.
struct MonthCalendarView: View {
    let snapshot: WidgetSnapshot
    var showsSummary = false
    var now = Date()
    private var calendar: Calendar { Stats.calendar }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if showsSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.monthStart, format: .dateTime.month(.wide)).font(.headline).foregroundStyle(WidgetColors.text)
                    Text("\(snapshot.workoutDaysInMonth.count)").font(.largeTitle.bold()).foregroundStyle(WidgetColors.good)
                    Text("gym days").font(.caption).foregroundStyle(WidgetColors.textDim)
                    Spacer(minLength: 0)
                    if snapshot.weekStreak > 0 {
                        Label("\(snapshot.weekStreak) wk streak", systemImage: "flame.fill")
                            .font(.caption.bold()).foregroundStyle(WidgetColors.streak)
                    }
                }
                .frame(width: 96, alignment: .leading)
            }
            grid
        }
    }

    private var grid: some View {
        let days = calendar.range(of: .day, in: .month, for: snapshot.monthStart)?.count ?? 30
        let lead = (calendar.component(.weekday, from: snapshot.monthStart) - calendar.firstWeekday + 7) % 7
        let today = calendar.isDate(now, equalTo: snapshot.monthStart, toGranularity: .month) ? calendar.component(.day, from: now) : 0
        let cells: [Int] = Array(repeating: 0, count: lead) + Array(1...days)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        return VStack(alignment: .leading, spacing: 3) {
            if !showsSummary {
                Text(snapshot.monthStart, format: .dateTime.month(.abbreviated)).font(.caption.bold())
                    .foregroundStyle(WidgetColors.textDim)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).font(.system(size: 8, weight: .semibold)).foregroundStyle(WidgetColors.textDim)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if day == 0 {
                        Color.clear.frame(height: 16)
                    } else {
                        let trained = snapshot.workoutDaysInMonth.contains(day)
                        Text("\(day)")
                            .font(.system(size: 9, weight: trained ? .bold : .regular))
                            .foregroundStyle(trained ? WidgetColors.onGood : (day > today && today > 0 ? WidgetColors.textDim.opacity(0.5) : WidgetColors.text))
                            .frame(width: 17, height: 16)
                            .background(trained ? WidgetColors.good : .clear, in: Circle())
                            .overlay(Circle().stroke(day == today ? WidgetColors.accent : .clear, lineWidth: 1))
                    }
                }
            }
        }
    }
}

/// Lock screen circular: gym days this week as a gauge.
struct LockDaysView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        Gauge(value: Double(min(snapshot.daysThisWeek, snapshot.weeklyGoal)), in: 0...Double(snapshot.weeklyGoal)) {
            Image(systemName: "dumbbell.fill")
        } currentValueLabel: {
            Text("\(snapshot.daysThisWeek)")
        }
        .gaugeStyle(.accessoryCircular)
    }
}

/// Lock screen rectangular: last workout + how long ago.
struct LockLastWorkoutView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Last workout", systemImage: "dumbbell.fill").font(.caption2.bold())
            if let name = snapshot.lastWorkoutName, let date = snapshot.lastWorkoutDate {
                Text(name).font(.headline).lineLimit(1)
                Text("\(Text(date, style: .relative)) ago").font(.caption)
            } else {
                Text("No workouts yet").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
