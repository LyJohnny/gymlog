import Foundation
import GymCore
import SwiftData

/// What a watch command may do when it reaches the phone late (queued while the two were apart). No UI, so it can be
/// tested on the Mac (symlinked into Packages/GymCore/Tests/GymCoreTests).
///
/// The rule: only the newest event drives the workout. A command older than something that already happened on the phone
/// still logs its own set, but never touches the running rest, another set, or the end of the workout.
enum WatchReplay {
    /// A Finish older than this at delivery is dropped: he may have kept training since. He can finish again.
    static let finishWindow: TimeInterval = 120
    /// Delivered within this long after the tap = live. (Pausing a rest leaves no time stamp to compare with, so a paused
    /// rest gives way to a live tick only.)
    static let liveWindow: TimeInterval = 10
    /// Rounding slack when comparing times that went through a timer's end date.
    private static let slack: TimeInterval = 0.01

    enum Tick: Equatable {
        /// The newest event, and its rest is still running (or it has none): same as a tap on the phone.
        case drivesRest
        /// The newest event, but its own rest is already over: ends the older rest, starts none.
        case restAlreadyOver
        /// Something newer happened: log the set, nothing else.
        case logOnly
        /// Already ticked.
        case nothing
    }

    static func tick(_ set: SetEntry, at: Date, rest: RestTimerState?, now: Date = Date()) -> Tick {
        guard !set.isCompleted, let workout = set.workoutExercise?.workout else { return .nothing }
        if hasNewerEvent(in: workout, than: at, rest: rest, now: now) { return .logOnly }
        return set.restSeconds > 0 && at.addingTimeInterval(TimeInterval(set.restSeconds)) <= now ? .restAlreadyOver : .drivesRest
    }

    /// Skip and +/-15 s, meant for the rest that was running when they were tapped.
    static func adjustsRest(in workout: Workout, at: Date, rest: RestTimerState?, now: Date = Date()) -> Bool {
        !hasNewerEvent(in: workout, than: at, rest: rest, now: now)
    }

    /// `lastEdit`: when the workout was last changed on the phone (`EditClock`).
    static func finishes(_ workout: Workout, at: Date, rest: RestTimerState?, lastEdit: Date?, now: Date = Date()) -> Bool {
        if now.timeIntervalSince(at) > finishWindow { return false }
        if let lastEdit, lastEdit > at { return false }
        return !hasNewerEvent(in: workout, than: at, rest: rest, now: now)
    }

    /// A set ticked, a rest (re)started or paused, or the workout paused, resumed or finished after `at`.
    static func hasNewerEvent(in workout: Workout, than at: Date, rest: RestTimerState?, now: Date) -> Bool {
        if workout.endedAt != nil || workout.pausedAt != nil { return true }
        if let resumed = workout.resumedAt, resumed > at { return true }
        if workout.entries.contains(where: { $0.sets.contains { ($0.completedAt ?? .distantPast) > at } }) { return true }
        guard let rest else { return false }
        return rest.isPaused ? now.timeIntervalSince(at) > liveWindow : rest.startedAt > at.addingTimeInterval(slack)
    }

    /// The set a command names, in its unfinished workout (active, or paused since).
    static func set(_ setID: UUID, workoutID: UUID, in context: ModelContext) -> SetEntry? {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == workoutID && $0.endedAt == nil })
        return try? context.fetch(d).first?.entries.lazy.flatMap(\.sets).first { $0.id == setID }
    }

    /// Ticks the set at `at` with its own values; no rest timer, no other set. `placeholder` fills what was left empty.
    static func log(_ set: SetEntry, weight: Double?, reps: Int?, placeholder: (weight: Double?, reps: Int?), at: Date) {
        guard !set.isCompleted else { return }
        set.weight = weight ?? set.weight ?? placeholder.weight
        set.reps = reps ?? set.reps ?? placeholder.reps
        set.completedAt = at
    }

    /// A rest that ended while nobody watched was noted as taken in full. If the next set was ticked before its end,
    /// what was really taken is the time between the two.
    static func shortenRest(before at: Date, in workout: Workout) {
        let ticked = workout.entries.flatMap(\.sets).filter { $0.completedAt != nil }
        guard let last = ticked.max(by: { $0.completedAt! < $1.completedAt! }), last.restTakenSeconds == last.restSeconds else { return }
        let taken = Int(at.timeIntervalSince(last.completedAt!))
        if taken >= 0, taken < last.restSeconds { last.restTakenSeconds = taken }
    }

    /// When the active workout was last edited on the phone. Edits carry no time of their own, so this compares what
    /// the workout contains each time the session reports a change; the end of a rest is not an edit.
    struct EditClock {
        private(set) var lastEdit: Date?
        private var workoutID: UUID?
        private var content: [String] = []

        /// The session reported a change (or is about to be changed by a watch command: call it before that too).
        mutating func note(_ workout: Workout?, now: Date = Date()) {
            let new = Self.content(of: workout)
            if workout?.id == workoutID, new != content { lastEdit = now }
            if workout?.id != workoutID { lastEdit = nil }
            workoutID = workout?.id
            content = new
        }

        /// A watch command changed the workout: not an edit on the phone.
        mutating func absorb(_ workout: Workout?) {
            let kept = workout?.id == workoutID ? lastEdit : nil
            note(workout)
            lastEdit = kept
        }

        private static func content(of workout: Workout?) -> [String] {
            guard let workout else { return [] }
            return [workout.name, workout.notes, "\(workout.startedAt.timeIntervalSinceReferenceDate)"] + workout.sortedEntries.flatMap { e in
                [e.exercise?.name ?? "", e.notes] + e.sortedSets.map { s in
                    "\(s.id) \(s.typeRaw) \(s.weight ?? -1) \(s.reps ?? -1) \(s.rpe ?? -1) \(s.restSeconds) \(s.isCompleted)"
                }
            }
        }
    }
}
