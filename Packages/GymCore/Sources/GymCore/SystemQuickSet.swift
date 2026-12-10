import Foundation
import SwiftData

// "System" area: what the lock screen (Live Activity), notifications and later the watch need from the store.

/// The active workout as the lock screen / watch show it.
public struct WorkoutProgress: Equatable, Sendable {
    public var workoutID: UUID
    public var name: String
    public var startedAt: Date
    public var setsDone: Int
    public var setsTotal: Int
    /// Next unchecked set in workout order (the lock-screen "Done" button completes it); nil when all are done.
    public var nextSetID: UUID?
    /// Exercise of the next unchecked set ("Chest Press (Machine)"), "" when none.
    public var nextExercise: String
    /// "90 lb x 8 (set 3 of 4)" for the next unchecked set (placeholders when empty), "" when none.
    public var nextSetText: String

    public init(workoutID: UUID, name: String, startedAt: Date, setsDone: Int, setsTotal: Int, nextSetID: UUID?,
                nextExercise: String, nextSetText: String) {
        self.workoutID = workoutID
        self.name = name
        self.startedAt = startedAt
        self.setsDone = setsDone
        self.setsTotal = setsTotal
        self.nextSetID = nextSetID
        self.nextExercise = nextExercise
        self.nextSetText = nextSetText
    }
}

/// Completing a set outside the workout screen (lock screen now, watch later). Same rules as `WorkoutSession`:
/// empty fields take the placeholders (template value, else last time's), the running rest's time taken is recorded,
/// and the set's own rest starts. Commands carry the set id so replays are harmless.
public enum QuickSet {
    public enum Outcome: Equatable, Sendable {
        /// The set was checked; the new rest timer (nil when the set's rest is off).
        case completed(RestTimerState?)
        /// Already checked: nothing changed.
        case alreadyCompleted
        /// No active workout, or the set is not in it.
        case notFound
    }

    /// The unfinished workout (`endedAt == nil`), newest first.
    public static func activeWorkout(in context: ModelContext) -> Workout? {
        var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil },
                                         sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    /// First unchecked set in workout order.
    public static func nextUnchecked(in workout: Workout) -> SetEntry? {
        for entry in workout.sortedEntries {
            if let set = entry.sortedSets.first(where: { !$0.isCompleted }) { return set }
        }
        return nil
    }

    /// Dim placeholder values: the template's set at the same position, else last time's set at the same position.
    public static func placeholder(for set: SetEntry, in context: ModelContext) -> (weight: Double?, reps: Int?) {
        guard let entry = set.workoutExercise, let exercise = entry.exercise,
              let index = entry.sortedSets.firstIndex(where: { $0.id == set.id }) else { return (nil, nil) }
        if let id = entry.workout?.templateID {
            var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            if let template = try? context.fetch(d).first,
               let te = template.sortedExercises.first(where: { $0.exercise?.persistentModelID == exercise.persistentModelID }) {
                let sets = te.sortedSets
                if index < sets.count, sets[index].weight != nil || sets[index].reps != nil {
                    return (sets[index].weight, sets[index].reps)
                }
            }
        }
        let previous = Stats.previousSets(for: exercise, excluding: entry.workout)
        return index < previous.count ? (previous[index].weight, previous[index].reps) : (nil, nil)
    }

    /// "90 lb x 8 (set 3 of 4)" for `set` itself (typed values, else placeholders).
    public static func setText(for set: SetEntry, in context: ModelContext) -> String {
        guard let sets = set.workoutExercise?.sortedSets, let i = sets.firstIndex(where: { $0.id == set.id }) else { return "" }
        let p = placeholder(for: set, in: context)
        return WorkoutLogic.nextSetText(weight: set.weight ?? p.weight, reps: set.reps ?? p.reps, number: i + 1, count: sets.count)
    }

    public static func progress(of workout: Workout, in context: ModelContext) -> WorkoutProgress {
        let sets = workout.entries.flatMap(\.sets)
        let next = nextUnchecked(in: workout)
        return WorkoutProgress(workoutID: workout.id, name: workout.name, startedAt: workout.startedAt,
                               setsDone: sets.filter(\.isCompleted).count, setsTotal: sets.count, nextSetID: next?.id,
                               nextExercise: next?.workoutExercise?.exercise?.name ?? "",
                               nextSetText: next.map { setText(for: $0, in: context) } ?? "")
    }

    /// Saves the rest taken under `timer` on the set that owns it (what skipping or checking the next set does).
    public static func recordRestTaken(_ timer: RestTimerState?, in context: ModelContext, now: Date = Date()) {
        guard let timer, let owner = timer.setID, let workout = activeWorkout(in: context),
              let set = workout.entries.lazy.flatMap(\.sets).first(where: { $0.id == owner }) else { return }
        set.restTakenSeconds = restTaken(timer, now: now)
    }

    /// Seconds of rest taken: the planned total once the timer has run out (same as the relaunch path, so a Done tapped
    /// long after the rest ended does not count the idle time as rest), otherwise the time since it started.
    public static func restTaken(_ timer: RestTimerState, now: Date) -> Int {
        if !timer.isPaused, timer.isFinished(at: now) { return Int(timer.total) }
        return max(0, Int(now.timeIntervalSince(timer.startedAt)))
    }

    /// Checks the set `setID` of the active workout and saves. Idempotent: an already-checked set is left alone.
    public static func complete(setID: UUID, in context: ModelContext, currentTimer: RestTimerState?,
                                now: Date = Date()) throws -> Outcome {
        guard let workout = activeWorkout(in: context),
              let set = workout.entries.lazy.flatMap(\.sets).first(where: { $0.id == setID }) else { return .notFound }
        if set.isCompleted { return .alreadyCompleted }
        let p = placeholder(for: set, in: context)
        if set.weight == nil { set.weight = p.weight }
        if set.reps == nil { set.reps = p.reps }
        recordRestTaken(currentTimer, in: context, now: now)
        set.completedAt = now
        var timer: RestTimerState?
        if set.restSeconds > 0 {
            let next = nextAfter(set, in: context)
            timer = .start(seconds: TimeInterval(set.restSeconds), now: now, setID: set.id,
                           exerciseName: set.workoutExercise?.exercise?.name ?? "", nextSetText: next.text,
                           nextSetNumber: next.number, setCount: next.count,
                           workoutName: workout.name, workoutStartedAt: workout.startedAt)
        }
        try context.save()
        return .completed(timer)
    }

    /// Next-set text after `set`, same wording as the workout screen: the next unchecked set of the same exercise,
    /// else the next exercise's name, else "Last set done".
    static func nextAfter(_ set: SetEntry, in context: ModelContext) -> (text: String, number: Int?, count: Int?) {
        guard let entry = set.workoutExercise else { return ("", nil, nil) }
        let sets = entry.sortedSets
        if let i = sets.firstIndex(where: { $0.order > set.order && !$0.isCompleted }) {
            let p = placeholder(for: sets[i], in: context)
            return (WorkoutLogic.nextSetText(weight: sets[i].weight ?? p.weight, reps: sets[i].reps ?? p.reps,
                                             number: i + 1, count: sets.count), i + 1, sets.count)
        }
        if let nextEntry = entry.workout?.sortedEntries.first(where: { $0.order > entry.order }) {
            return (nextEntry.exercise?.name ?? "", nil, nil)
        }
        return ("Last set done", nil, nil)
    }
}

/// The "Rest complete" local notification: one fixed identifier, so rescheduling replaces instead of stacking.
public enum RestNotice {
    public static let identifier = "gymlog.rest-complete"
    public static let title = "Rest complete"

    /// "Next: Chest Press (Machine) - 90 lb x 8 (set 3 of 4)", "Next: Leg Curl" (next exercise) or "Last set done".
    public static func body(for state: RestTimerState) -> String {
        let next = state.nextSetText.trimmingCharacters(in: .whitespaces)
        if next.isEmpty || next == "Last set done" { return "Last set done" }
        let sameExercise = state.nextSetNumber != nil || next.contains("(set ")
        if sameExercise, !state.exerciseName.isEmpty { return "Next: \(state.exerciseName) - \(next)" }
        return "Next: \(next)"
    }

    /// When the notification should fire; nil = nothing should be pending (no timer, paused, or already over).
    public static func fireDate(for state: RestTimerState?, now: Date = Date()) -> Date? {
        guard let state, !state.isPaused, state.endsAt > now else { return nil }
        return state.endsAt
    }
}

extension GymStore {
    /// The app-group store opened without saving, for widgets (never a second writer). Throws when the app has not
    /// created the store yet.
    public static func makeReadOnlyContainer() throws -> ModelContainer {
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let url = group.appending(path: "GymLog.store")
        guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, allowsSave: false))
    }
}
