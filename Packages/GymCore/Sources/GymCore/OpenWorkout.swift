import Foundation

// A workout left open: when it was last touched, where a late Finish ends it, and when it may be backed up.

/// When he last changed the open workout on the phone (typed a value, added a set, renamed it...). A tick carries its own
/// time, other edits don't, so this keeps the newest one in app-group defaults, tagged with the workout's id. Used to see
/// that he was still there, or that a workout is idle; it is the end of a workout only when no set is ticked.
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
        /// False: no set is ticked at all, `date` is the last edit.
        public var isSet: Bool
    }

    /// Where Finish ends the active workout unless he picks "End now"; nil = now, as always. Walks what he did in order (sets
    /// ticked, the last edit, pauses) up to the first break of more than `staleAfter` that has a set before it, and ends at
    /// the last set ticked before it (without any set in the workout: at the last edit). Whatever came after the break stays
    /// in the workout but does not hide it: one set ticked two days later is not a two-day workout. Paused time is no break,
    /// so a long session without one is never cut. Nil for a paused workout (it ends at its pause), when he set an end time
    /// himself, and when that end would not be after the start.
    ///
    /// A set's time is when it was last ticked: un-ticked and ticked again, it counts as done then. Times still to come (the
    /// clock was set back) say nothing and are left out.
    public static func end(of workout: Workout, planned: Date?, lastEdit: Date?, now: Date = Date()) -> End? {
        guard workout.isActive, planned == nil else { return nil }
        let start = workout.startedAt
        let sets = workout.entries.flatMap(\.sets).compactMap(\.completedAt).filter { $0 <= now }.map { max($0, start) }
        // Starting a workout is saved like an edit; that one is not something he did in it.
        let edit = lastEdit.flatMap { $0 <= now && $0.timeIntervalSince(start) >= 60 ? $0 : nil }
        let pauses = (workout.pauseSpans ?? []) + [workout.resumedAt].compactMap { $0 }
        let did = (sets + [edit].compactMap { $0 } + pauses.filter { $0 >= start && $0 <= now }).sorted()
        let breaks = zip(did, did.dropFirst() + [now]).filter { from, to in
            to.timeIntervalSince(from) - pausedTime(workout, from: from, to: to) > staleAfter
        }.map(\.0)
        guard sets.isEmpty else {
            // Before the first set nothing was done that could end there; a set at the start would make it zero long.
            return breaks.lazy.compactMap { breakAt in sets.filter { $0 > start && $0 <= breakAt }.max() }.first
                .map { End(date: $0, isSet: true) }
        }
        return breaks.first.flatMap { $0.timeIntervalSince(start) >= 60 ? End(date: $0, isSet: false) : nil }
    }

    private static func pausedTime(_ workout: Workout, from: Date, to: Date) -> TimeInterval {
        guard let spans = workout.pauseSpans, spans.count >= 2 else {
            // Paused before spans were recorded: only the total and the resume are known.
            guard let resumed = workout.resumedAt, resumed > from, resumed <= to else { return 0 }
            return workout.pausedSeconds ?? 0
        }
        return stride(from: 0, to: spans.count - 1, by: 2).reduce(0) { total, i in
            total + max(0, min(spans[i + 1], to).timeIntervalSince(max(spans[i], from)))
        }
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
