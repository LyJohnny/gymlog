import Foundation
import SwiftData

/// Pausing a workout to come back to it later (waiting for a machine, doing another workout meanwhile).
///
/// States, all keyed on two dates of `Workout`:
/// - active: `endedAt == nil && pausedAt == nil` (at most one; `QuickSet.activeWorkout`)
/// - paused: `endedAt == nil && pausedAt != nil` (any number)
/// - finished: `endedAt != nil` (the only state History, stats, PRs, "Previous", widgets and the exporter read)
/// Paused time is kept as absolute dates (`pausedAt`) plus a running total (`pausedSeconds`), never a ticking counter.
public enum WorkoutPause {
    /// Marks the active workout paused. False (nothing changed) when it is already paused or finished.
    @discardableResult
    public static func pause(_ workout: Workout, now: Date = Date()) -> Bool {
        guard workout.isActive else { return false }
        workout.pausedAt = max(now, workout.startedAt)
        return true
    }

    /// Makes a paused workout unpaused again, adding the pause to `pausedSeconds`. False when it was not paused.
    @discardableResult
    public static func resume(_ workout: Workout, now: Date = Date()) -> Bool {
        guard workout.isPaused, let pausedAt = workout.pausedAt else { return false }
        workout.pausedSeconds = (workout.pausedSeconds ?? 0) + max(0, now.timeIntervalSince(pausedAt))
        workout.pausedAt = nil
        return true
    }

    /// End time for finishing: the moment it was paused (finishing a paused workout later does not count the wait),
    /// else `planned` (Adjust Start/End Time), else now. Never before the start.
    public static func finishEnd(for workout: Workout, planned: Date?, now: Date = Date()) -> Date {
        max(workout.pausedAt ?? planned ?? now, workout.startedAt)
    }

    /// Paused workouts, most recently paused first.
    public static func pausedWorkouts(in context: ModelContext) -> [Workout] {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.pausedAt != nil },
                                         sortBy: [SortDescriptor(\.pausedAt, order: .reverse)])
        return (try? context.fetch(d)) ?? []
    }

    /// Repairs "two active workouts" (should never happen; e.g. a crash between steps): keeps the newest active and
    /// pauses the others at `now`. Returns how many were paused. Does not save.
    @discardableResult
    public static func enforceSingleActive(in context: ModelContext, now: Date = Date()) -> Int {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.pausedAt == nil },
                                         sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        let active = (try? context.fetch(d)) ?? []
        for workout in active.dropFirst() { pause(workout, now: now) }
        return max(0, active.count - 1)
    }

    /// "2 of 4 sets" for the paused list.
    public static func setsText(_ workout: Workout) -> String {
        let sets = workout.entries.flatMap(\.sets)
        return "\(sets.filter(\.isCompleted).count) of \(sets.count) set\(sets.count == 1 ? "" : "s")"
    }
}
