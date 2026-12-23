import Foundation
import SwiftData
import UserNotifications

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
    /// The exercise being done (Live Activity): while resting, the one whose set was just ticked; otherwise the one of
    /// the next unchecked set; when all are done, the one ticked last. "" when the workout has no exercise.
    public var currentExercise: String

    public init(workoutID: UUID, name: String, startedAt: Date, setsDone: Int, setsTotal: Int, nextSetID: UUID?,
                nextExercise: String, nextSetText: String, currentExercise: String = "") {
        self.workoutID = workoutID
        self.name = name
        self.startedAt = startedAt
        self.setsDone = setsDone
        self.setsTotal = setsTotal
        self.nextSetID = nextSetID
        self.nextExercise = nextExercise
        self.nextSetText = nextSetText
        self.currentExercise = currentExercise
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

    /// The active workout: unfinished and not paused (`WorkoutPause`), newest first. A paused workout is never
    /// returned, so lock-screen Done/Skip and the Live Activity ignore it.
    public static func activeWorkout(in context: ModelContext) -> Workout? {
        var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.pausedAt == nil },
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

    /// Dim placeholder values (`TemplateMerge.placeholder`): the set's own template set, else last time's set at the
    /// same position.
    public static func placeholder(for set: SetEntry, in context: ModelContext) -> (weight: Double?, reps: Int?) {
        guard let entry = set.workoutExercise, let exercise = entry.exercise else { return (nil, nil) }
        var template: WorkoutTemplate?
        if let id = entry.workout?.templateID {
            var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            template = try? context.fetch(d).first
        }
        return TemplateMerge.placeholder(for: set, template: template,
                                         previous: Stats.previousSets(for: exercise, excluding: entry.workout))
    }

    /// "90 lb x 8 (set 3 of 4)" for `set` itself (typed values, else placeholders).
    public static func setText(for set: SetEntry, in context: ModelContext) -> String {
        guard let sets = set.workoutExercise?.sortedSets, let i = sets.firstIndex(where: { $0.id == set.id }) else { return "" }
        let p = placeholder(for: set, in: context)
        return WorkoutLogic.nextSetText(weight: set.weight ?? p.weight, reps: set.reps ?? p.reps, number: i + 1, count: sets.count)
    }

    /// `timer`: the saved rest timer; while it runs (or is paused) its set's exercise is the current one.
    public static func progress(of workout: Workout, in context: ModelContext, timer: RestTimerState? = nil,
                                now: Date = Date()) -> WorkoutProgress {
        let sets = workout.entries.flatMap(\.sets)
        let next = nextUnchecked(in: workout)
        return WorkoutProgress(workoutID: workout.id, name: workout.name, startedAt: workout.clockStart(),
                               setsDone: sets.filter(\.isCompleted).count, setsTotal: sets.count, nextSetID: next?.id,
                               nextExercise: next?.workoutExercise?.exercise?.name ?? "",
                               nextSetText: next.map { setText(for: $0, in: context) } ?? "",
                               currentExercise: currentExercise(of: workout, next: next, timer: timer, now: now))
    }

    /// See `WorkoutProgress.currentExercise`. A finished rest no longer counts (the next set is what he is on).
    static func currentExercise(of workout: Workout, next: SetEntry?, timer: RestTimerState?, now: Date) -> String {
        let sets = workout.entries.flatMap(\.sets)
        if let timer, !timer.isFinished(at: now), let owner = timer.setID,
           let set = sets.first(where: { $0.id == owner }), let name = set.workoutExercise?.exercise?.name {
            return name
        }
        if let name = next?.workoutExercise?.exercise?.name { return name }
        let lastDone = sets.filter(\.isCompleted).max { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
        return lastDone?.workoutExercise?.exercise?.name ?? workout.sortedEntries.first?.exercise?.name ?? ""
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

    /// The lock-screen Done. Each tap carries the set its card showed, so two taps on one card log one set; but a card
    /// can redraw between two quick taps, and the second then stands for the set after. Nobody does a set that fast, so
    /// a Done within 2 s of the last completed set changes nothing.
    public static func completeFromLockScreen(setID: UUID, in context: ModelContext, currentTimer: RestTimerState?,
                                              now: Date = Date()) throws -> Outcome {
        let last = activeWorkout(in: context)?.entries.flatMap(\.sets).compactMap(\.completedAt).max()
        if let last, (0..<2).contains(now.timeIntervalSince(last)) { return .alreadyCompleted }
        return try complete(setID: setID, in: context, currentTimer: currentTimer, now: now)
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
                           workoutName: workout.name, workoutStartedAt: workout.clockStart(now: now))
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

    /// Makes the pending notification match `state`: replaced (same identifier) while a rest runs, removed otherwise.
    /// Running it again for the same state leaves the same single notification.
    /// `cardShowsNext`: the lock-screen card carries the next set, so the banner only says that the rest is over.
    public static func apply(_ state: RestTimerState?, cardShowsNext: Bool, now: Date = Date(), to center: RestNoticeCenter) {
        guard let state, let fire = fireDate(for: state, now: now) else {
            // Pending only: when the rest ends naturally the app clears its timer at that same moment, and removing the
            // delivered one too wiped the banner the instant it appeared (seen in the simulator).
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        if !cardShowsNext { content.body = body(for: state) }
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.threadIdentifier = "rest"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger), withCompletionHandler: nil)
    }
}

/// The part of `UNUserNotificationCenter` a rest notice needs (tests use a fake).
public protocol RestNoticeCenter {
    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)?)
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: RestNoticeCenter {}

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
