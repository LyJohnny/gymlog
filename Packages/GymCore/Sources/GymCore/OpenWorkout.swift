import Foundation

// A workout left open: when it was last touched, where a late Finish ends it, and when it may be backed up.

/// When he last changed the open workout on the phone (typed a value, added a set, renamed it...). A tick carries its own
/// time, other edits don't, so this keeps the newest one in app-group defaults, tagged with the workout's id. Used only
/// when no set is ticked, and to see that a workout is idle.
public struct LastEditStore {
    static let key = "lastWorkoutEdit"
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = GymStore.sharedDefaults) { self.defaults = defaults }

    public func save(_ date: Date, for workoutID: UUID) {
        defaults.set(["workout": workoutID.uuidString, "at": date.timeIntervalSince1970], forKey: Self.key)
    }

    public func load(for workoutID: UUID) -> Date? {
        guard let dict = defaults.dictionary(forKey: Self.key), dict["workout"] as? String == workoutID.uuidString,
              let t = dict["at"] as? Double else { return nil }
        return Date(timeIntervalSince1970: t)
    }
}

/// Finish on a workout he forgot: "now" would make it hours or days long.
public enum ForgottenWorkout {
    /// Nothing happened for longer than this: he had left.
    public static let staleAfter: TimeInterval = 3 * 3600

    public struct End: Equatable, Sendable {
        public var date: Date
        /// False: no set is ticked, `date` is the last edit.
        public var isSet: Bool
    }

    /// Where Finish ends the active workout unless he picks "End now"; nil = now, as always. Keys on the last ticked
    /// set (the last edit when none is ticked), so a long session with a recent tick is never cut. Resuming a paused
    /// workout counts as being there. Nil for a paused workout (it ends at its pause) and when he set an end time himself.
    public static func end(of workout: Workout, planned: Date?, lastEdit: Date?, now: Date = Date()) -> End? {
        guard workout.isActive, planned == nil else { return nil }
        let lastSet = lastTickedSet(workout)
        let last = lastSet ?? max(lastEdit ?? workout.startedAt, workout.startedAt)
        guard now.timeIntervalSince(max(last, workout.resumedAt ?? last)) > staleAfter else { return nil }
        return End(date: max(last, workout.startedAt), isSet: lastSet != nil)
    }

    private static func lastTickedSet(_ workout: Workout) -> Date? {
        workout.entries.flatMap(\.sets).compactMap(\.completedAt).max()
    }
}

/// Automatic backups while a workout is open: every tick is a save, so not while he trains, but a workout left open must
/// not hold them up.
public enum OpenWorkoutBackup {
    public static let idleAfter: TimeInterval = 30 * 60

    /// `workout`: the active one, nil when there is none.
    public static func mayRun(_ workout: Workout?, lastEdit: Date?, now: Date = Date()) -> Bool {
        guard let workout else { return true }
        let idle = now.timeIntervalSince(max(WorkoutPause.lastActivity(workout), lastEdit ?? .distantPast))
        // Negative: the clock was set back. Don't wait for it to catch up.
        return idle >= idleAfter || idle < 0
    }
}
