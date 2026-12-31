import Foundation
import SwiftData

/// Pausing a workout to come back to it later (waiting for a machine, doing another workout meanwhile).
///
/// States, all keyed on two dates of `Workout`:
/// - active: `endedAt == nil && pausedAt == nil` (at most one; `QuickSet.activeWorkout`)
/// - paused: `endedAt == nil && pausedAt != nil` (any number)
/// - finished: `endedAt != nil` (the only state History, stats, PRs, "Previous", widgets and the exporter read)
/// Paused time is kept as absolute dates (`pausedAt`, `pauseSpans`), never a ticking counter.
public enum WorkoutPause {
    /// Marks the active workout paused at `now`. False (nothing changed) when it is already paused or finished.
    @discardableResult
    public static func pause(_ workout: Workout, now: Date = Date()) -> Bool {
        guard workout.isActive else { return false }
        workout.pausedAt = max(now, workout.resumedAt ?? workout.startedAt)
        return true
    }

    /// When pausing should be recorded: a planned end ("Adjust Start/End Time") earlier than now is kept as the
    /// pause moment, so finishing the paused workout later still ends it there.
    public static func pauseMoment(planned: Date?, now: Date = Date()) -> Date {
        guard let planned, planned < now else { return now }
        return planned
    }

    /// Makes a paused workout unpaused again: the pause is recorded as a span and a new active stretch starts at
    /// `now`. False when it was not paused.
    @discardableResult
    public static func resume(_ workout: Workout, now: Date = Date()) -> Bool {
        guard workout.isPaused, let pausedAt = workout.pausedAt else { return false }
        let end = max(now, pausedAt)
        workout.pauseSpans = (workout.pauseSpans ?? []) + [pausedAt, end]
        workout.pausedSeconds = (workout.pausedSeconds ?? 0) + end.timeIntervalSince(pausedAt)
        workout.pausedAt = nil
        workout.resumedAt = end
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

    /// Last thing that happened in a workout: its latest checked set, else its last resume, else its start.
    public static func lastActivity(_ workout: Workout) -> Date {
        let lastSet = workout.entries.flatMap(\.sets).compactMap(\.completedAt).max()
        return [lastSet, workout.resumedAt, workout.startedAt].compactMap { $0 }.max() ?? workout.startedAt
    }

    /// Repairs "two active workouts" (should never happen; e.g. a crash between steps): keeps the newest active and
    /// pauses the others at their last activity (not at launch, which would invent hours of workout), or before a break
    /// where Finish would end them (`ForgottenWorkout`). Returns how many were paused. Does not save.
    @discardableResult
    public static func enforceSingleActive(in context: ModelContext, now: Date = Date()) -> Int {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.pausedAt == nil },
                                         sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        let active = (try? context.fetch(d)) ?? []
        for workout in active.dropFirst() {
            let end = ForgottenWorkout.end(of: workout, planned: nil, lastEdit: nil, now: now)?.date
            pause(workout, now: end ?? lastActivity(workout))
        }
        return max(0, active.count - 1)
    }

    /// Start of the most recent closed pause, if any (the watch ends a stretch it missed the pause of there).
    public static func lastPauseStart(_ workout: Workout) -> Date? {
        guard let spans = workout.pauseSpans, spans.count >= 2 else { return nil }
        return spans[spans.count - 2]
    }

    /// "2 of 4 sets" for the paused list.
    public static func setsText(_ workout: Workout) -> String {
        let sets = workout.entries.flatMap(\.sets)
        return "\(sets.filter(\.isCompleted).count) of \(sets.count) set\(sets.count == 1 ? "" : "s")"
    }

    // MARK: Days

    /// Time actually trained in a gym visit: the sum of its workouts' durations (paused time and the gaps between
    /// workouts left out). For History's day header and the "last workout" widget.
    public static func activeTime(of workouts: [Workout]) -> TimeInterval {
        workouts.reduce(0) { $0 + $1.duration() }
    }

    /// Finished workouts that ENDED at or after `date` (Start's "Today" row: a workout started days ago, paused,
    /// and finished today counts today).
    public static func finished(endedSince date: Date) -> Predicate<Workout> {
        #Predicate<Workout> { w in w.endedAt.flatMap { $0 >= date } ?? false }
    }

    // MARK: Template

    /// True when a workout that ended later already updated this template (its `lastPerformedAt` is after `workout`
    /// ended): finishing an older paused workout then must not move `lastPerformedAt` back nor auto-merge its older
    /// values over the newer ones. (The "Update Template?" prompt can still apply them if he chooses.)
    public static func templateIsNewer(_ template: WorkoutTemplate, than workout: Workout) -> Bool {
        guard let last = template.lastPerformedAt, let end = workout.endedAt else { return false }
        return last > end
    }

    /// `lastPerformedAt` = this workout's start, never moving backwards.
    public static func recordPerformed(_ workout: Workout, in template: WorkoutTemplate) {
        template.lastPerformedAt = max(template.lastPerformedAt ?? .distantPast, workout.startedAt)
    }
}

/// The bookkeeping half of finishing a workout (`WorkoutSession.finish` does the rest: unfinished sets, timer,
/// PRs, summary).
public enum WorkoutFinish {
    public struct Outcome: Equatable, Sendable {
        /// Merging would change the template (the "Update Template?" prompt may offer it).
        public var wouldUpdateTemplate: Bool
        /// The template was updated automatically.
        public var templateUpdated: Bool
    }

    /// Marks `workout` finished at `end` (a paused one stops being paused), records it on its template without ever
    /// moving `lastPerformedAt` back, and merges its values into the template when `alwaysUpdateTemplate` and no
    /// later-ended workout already updated it (`WorkoutPause.templateIsNewer`). Does not save.
    public static func close(_ workout: Workout, at end: Date, template: WorkoutTemplate?,
                             alwaysUpdateTemplate: Bool) -> Outcome {
        workout.endedAt = max(end, workout.startedAt)
        workout.pausedAt = nil
        guard let template else { return Outcome(wouldUpdateTemplate: false, templateUpdated: false) }
        let newer = WorkoutPause.templateIsNewer(template, than: workout)
        WorkoutPause.recordPerformed(workout, in: template)
        let would = TemplateMerge.mergeIntoTemplate(workout, into: template, apply: false)
        let auto = would && alwaysUpdateTemplate && !newer
        if auto { TemplateMerge.mergeIntoTemplate(workout, into: template) }
        return Outcome(wouldUpdateTemplate: would, templateUpdated: auto)
    }
}

/// One Health (HealthKit) workout session on the watch: a workout id and the start of the active stretch it covers.
public struct HealthStretch: Codable, Equatable, Sendable {
    public var id: UUID
    public var start: Date
    public init(id: UUID, start: Date) {
        self.id = id
        self.start = start
    }
}

/// Which interval the watch's Health session covers. Each active stretch of a workout is its own session, from the
/// stretch start (start or resume) to the pause, finish or switch, so saved Health workouts never overlap and never
/// contain paused time.
public enum HealthSessionPlan {
    /// What the watch must do: end the running session at `endAt` (if set), then start `start` at `startAt`.
    public struct Step: Equatable, Sendable {
        public var endAt: Date?
        /// Session key to remember (raw stretch start, used to compare with later snapshots).
        public var start: HealthStretch?
        /// When the new session starts (the stretch start, capped to `maxBackdate` ago and never before `endAt`).
        public var startAt: Date?
    }

    /// The session the snapshot asks for: the active workout's current stretch.
    public static func target(_ snapshot: WatchSnapshot) -> HealthStretch? {
        snapshot.active.map { HealthStretch(id: $0.id, start: $0.stretchStart ?? $0.startedAt) }
    }

    /// nil = nothing to do (the running session is the one wanted).
    public static func step(running: HealthStretch?, snapshot: WatchSnapshot, now: Date = Date(),
                            maxBackdate: TimeInterval = 3 * 3600) -> Step? {
        let target = target(snapshot)
        guard running != target else { return nil }
        var endAt: Date?
        if let running {
            // Finished: at its real end, which may be long past. Paused: at the pause. Same workout already resumed (the
            // paused snapshot was missed): at its last pause. Otherwise (the phone did not say) now.
            let pausedAt = snapshot.ended?.last { $0.id == running.id }?.endedAt
                ?? snapshot.paused?.first { $0.id == running.id }?.pausedAt
                ?? (snapshot.active?.id == running.id ? snapshot.active?.lastPausedAt : nil)
            endAt = max(running.start, min(now, pausedAt ?? now))
        }
        let startAt = target.map { max($0.start, now.addingTimeInterval(-maxBackdate), endAt ?? .distantPast) }
        return Step(endAt: endAt, start: target, startAt: startAt)
    }
}
