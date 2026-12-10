import Foundation
import SwiftData

/// Everything the home / lock screen widgets show, computed once per timeline.
public struct WidgetSnapshot: Equatable, Sendable {
    public struct LastDay: Equatable, Sendable {
        /// Start of that calendar day.
        public var date: Date
        public var workoutNames: [String]
        public var duration: TimeInterval
        public var volume: Double
    }

    public struct UpNext: Equatable, Sendable {
        public var name: String
        public var lastPerformedAt: Date?
    }

    public var weeklyGoal: Int
    public var daysThisWeek: Int
    /// Consecutive weeks with a gym day (same rule as Profile).
    public var weekStreak: Int
    public var lastDay: LastDay?
    /// The two templates untouched the longest (never-performed first).
    public var upNext: [UpNext]
    public var lastWorkoutName: String?
    public var lastWorkoutDate: Date?
    /// First day of the current month and the day numbers (1...31) with a workout.
    public var monthStart: Date
    public var workoutDaysInMonth: Set<Int>

    public static func empty(now: Date = Date(), weeklyGoal: Int = 3, calendar: Calendar = Stats.calendar) -> WidgetSnapshot {
        WidgetSnapshot(weeklyGoal: weeklyGoal, daysThisWeek: 0, weekStreak: 0, lastDay: nil, upNext: [],
                       lastWorkoutName: nil, lastWorkoutDate: nil,
                       monthStart: calendar.dateInterval(of: .month, for: now)?.start ?? now, workoutDaysInMonth: [])
    }
}

public enum WidgetData {
    /// `workouts` = finished workouts (active ones are ignored).
    public static func snapshot(workouts: [Workout], templates: [WorkoutTemplate], weeklyGoal: Int, now: Date = Date(),
                                calendar: Calendar = Stats.calendar) -> WidgetSnapshot {
        let finished = workouts.filter { $0.endedAt != nil && $0.startedAt <= now }
        var s = WidgetSnapshot.empty(now: now, weeklyGoal: max(1, weeklyGoal), calendar: calendar)

        if let week = calendar.dateInterval(of: .weekOfYear, for: now) {
            s.daysThisWeek = Set(finished.filter { week.contains($0.startedAt) }.map { calendar.startOfDay(for: $0.startedAt) }).count
        }
        s.weekStreak = Stats.weekStreak(finished, now: now, calendar: calendar)

        if let last = finished.max(by: { $0.startedAt < $1.startedAt }) {
            s.lastWorkoutName = last.name
            s.lastWorkoutDate = last.endedAt ?? last.startedAt
            let day = calendar.startOfDay(for: last.startedAt)
            let sameDay = finished.filter { calendar.startOfDay(for: $0.startedAt) == day }
            if let gymDay = Stats.gymDays(sameDay, calendar: calendar).first {
                s.lastDay = .init(date: day, workoutNames: gymDay.workouts.map(\.name), duration: WorkoutPause.activeTime(of: gymDay.workouts),
                                  volume: gymDay.volume)
            }
        }

        s.upNext = templates
            .sorted { ($0.lastPerformedAt ?? .distantPast, $0.sortOrder) < ($1.lastPerformedAt ?? .distantPast, $1.sortOrder) }
            .prefix(2)
            .map { .init(name: $0.name, lastPerformedAt: $0.lastPerformedAt) }

        if let month = calendar.dateInterval(of: .month, for: now) {
            s.workoutDaysInMonth = Set(finished.filter { month.contains($0.startedAt) }.map { calendar.component(.day, from: $0.startedAt) })
        }
        return s
    }

    /// Reads the store (widgets pass a read-only container) on a fresh context.
    public static func load(container: ModelContainer, weeklyGoal: Int, now: Date = Date(),
                            calendar: Calendar = Stats.calendar) -> WidgetSnapshot {
        let context = ModelContext(container)
        let workouts = (try? context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? []
        let templates = (try? context.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
        return snapshot(workouts: workouts, templates: templates, weeklyGoal: weeklyGoal, now: now, calendar: calendar)
    }
}
