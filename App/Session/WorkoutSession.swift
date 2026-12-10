import Foundation
import GymCore
import Observation
import SwiftData

/// The single app-wide API for changing the active workout. Screens read models directly but mutate only through here.
@MainActor @Observable
final class WorkoutSession {
    struct FinishSummary {
        let workout: Workout
        let duration: TimeInterval
        let volume: Double
        let prCount: Int
        /// 1-based count of finished workouts including this one ("your 1,350th workout").
        let workoutNumber: Int
        /// Sets/values differ from the template the workout was started from.
        let differsFromTemplate: Bool
        /// The template was updated automatically (AppSettings.alwaysUpdateTemplate).
        let templateUpdated: Bool
    }

    /// The unfinished workout (`endedAt == nil`), restored from the store on launch.
    private(set) var activeWorkout: Workout?
    /// The running/paused rest timer, nil when not resting.
    private(set) var restTimer: RestTimerState?

    let context: ModelContext
    let settings: AppSettings
    private let timer: RestTimerController

    init(context: ModelContext, settings: AppSettings = AppSettings(), timer: RestTimerController? = nil) {
        self.context = context
        self.settings = settings
        self.timer = timer ?? PersistingRestTimerController()
        var active = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil },
                                              sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        active.fetchLimit = 1
        activeWorkout = try? context.fetch(active).first
        restTimer = activeWorkout == nil ? nil : self.timer.loadPersisted()
        if activeWorkout == nil { self.timer.restTimerDidChange(from: nil, to: nil) }
    }

    // MARK: Starting

    /// Starts a workout from a template (sets/rests copied, weight/reps left empty so the template values are placeholders). Returns the existing active workout unchanged if there is one.
    @discardableResult
    func start(template: WorkoutTemplate, now: Date = Date()) -> Workout {
        if let activeWorkout { return activeWorkout }
        let workout = Workout(name: template.name, startedAt: now, templateID: template.id)
        context.insert(workout)
        for te in template.sortedExercises {
            let entry = WorkoutExercise(order: te.order, exercise: te.exercise, notes: te.notes)
            workout.entries.append(entry)
            for ts in te.sortedSets {
                entry.sets.append(SetEntry(order: ts.order, type: ts.type, seconds: ts.seconds, restSeconds: ts.restSeconds))
            }
        }
        template.lastPerformedAt = now
        activeWorkout = workout
        save()
        return workout
    }

    /// Starts an empty workout named by time of day ("Evening Workout"). Returns the existing active workout if there is one.
    @discardableResult
    func startEmpty(now: Date = Date()) -> Workout {
        if let activeWorkout { return activeWorkout }
        let hour = Calendar.current.component(.hour, from: now)
        let name = hour < 12 ? "Morning Workout" : hour < 17 ? "Afternoon Workout" : "Evening Workout"
        let workout = Workout(name: name, startedAt: now)
        context.insert(workout)
        activeWorkout = workout
        save()
        return workout
    }

    // MARK: Editing

    /// Appends an exercise with as many empty sets as last time (at least 1), using last time's rests or the default rest.
    @discardableResult
    func addExercise(_ exercise: Exercise) -> WorkoutExercise? {
        guard let workout = activeWorkout else { return nil }
        let entry = WorkoutExercise(order: (workout.entries.map(\.order).max() ?? -1) + 1, exercise: exercise)
        workout.entries.append(entry)
        let previous = Stats.previousSets(for: exercise, excluding: workout)
        let fallbackRest = exercise.defaultRestSeconds ?? settings.defaultRest
        for i in 0..<max(1, previous.count) {
            entry.sets.append(SetEntry(order: i, restSeconds: i < previous.count ? previous[i].restSeconds : fallbackRest))
        }
        save()
        return entry
    }

    /// Removes an exercise and its sets from the active workout.
    func removeExercise(_ entry: WorkoutExercise) {
        if let owner = restTimer?.setID, entry.sets.contains(where: { $0.id == owner }) { setTimer(nil) }
        context.delete(entry)
        save()
    }

    /// Appends a set copying the last set's weight, reps and rest ("+ Add Set (1:40)").
    @discardableResult
    func addSet(to entry: WorkoutExercise) -> SetEntry {
        let last = entry.sortedSets.last
        let set = SetEntry(order: (last?.order ?? -1) + 1, weight: last?.weight, reps: last?.reps, seconds: last?.seconds,
                           restSeconds: last?.restSeconds ?? entry.exercise?.defaultRestSeconds ?? settings.defaultRest)
        entry.sets.append(set)
        save()
        return set
    }

    /// Deletes a set (cancelling its rest timer) and renumbers the rest.
    func deleteSet(_ set: SetEntry) {
        if restTimer?.setID == set.id { setTimer(nil) }
        let entry = set.workoutExercise
        entry?.sets.removeAll { $0.id == set.id }
        context.delete(set)
        for (i, s) in (entry?.sortedSets ?? []).enumerated() { s.order = i }
        save()
    }

    /// Dim placeholder values for a set: the template's set at the same position, else last time's set at the same position.
    func placeholder(for set: SetEntry) -> (weight: Double?, reps: Int?) {
        guard let entry = set.workoutExercise, let exercise = entry.exercise,
              let index = entry.sortedSets.firstIndex(where: { $0.id == set.id }) else { return (nil, nil) }
        if let template = template(for: entry.workout),
           let te = template.sortedExercises.first(where: { $0.exercise?.persistentModelID == exercise.persistentModelID }) {
            let sets = te.sortedSets
            if index < sets.count, sets[index].weight != nil || sets[index].reps != nil { return (sets[index].weight, sets[index].reps) }
        }
        let previous = Stats.previousSets(for: exercise, excluding: entry.workout)
        return index < previous.count ? (previous[index].weight, previous[index].reps) : (nil, nil)
    }

    /// Checks a set (empty fields take the placeholders, starts its rest timer) or unchecks it (cancels its timer).
    func toggleSetDone(_ set: SetEntry, now: Date = Date()) {
        if set.isCompleted {
            set.completedAt = nil
            if restTimer?.setID == set.id { setTimer(nil) }
        } else {
            let p = placeholder(for: set)
            if set.weight == nil { set.weight = p.weight }
            if set.reps == nil { set.reps = p.reps }
            set.completedAt = now
            recordRestTaken(now: now)
            if set.restSeconds > 0 {
                setTimer(.start(seconds: TimeInterval(set.restSeconds), now: now, setID: set.id,
                                exerciseName: set.workoutExercise?.exercise?.name ?? "", nextSetText: nextSetText(after: set)))
            } else {
                setTimer(nil)
            }
        }
        save()
    }

    // MARK: Finishing

    /// Ends the active workout: unfinished sets are discarded or completed with placeholders, PRs recomputed, template
    /// updated if `settings.alwaysUpdateTemplate` and it changed. Nil when there is no active workout.
    @discardableResult
    func finish(discardUnfinished: Bool, now: Date = Date()) -> FinishSummary? {
        guard let workout = activeWorkout else { return nil }
        recordRestTaken(now: now)
        setTimer(nil)
        for entry in workout.entries {
            for set in entry.sets where !set.isCompleted {
                if discardUnfinished {
                    entry.sets.removeAll { $0.id == set.id }
                    context.delete(set)
                } else {
                    let p = placeholder(for: set)
                    if set.weight == nil { set.weight = p.weight }
                    if set.reps == nil { set.reps = p.reps }
                    set.completedAt = now
                }
            }
            for (i, s) in entry.sortedSets.enumerated() { s.order = i }
        }
        for entry in workout.entries where entry.sets.isEmpty {
            workout.entries.removeAll { $0 === entry }
            context.delete(entry)
        }
        workout.endedAt = now
        activeWorkout = nil
        let template = template(for: workout)
        template?.lastPerformedAt = workout.startedAt
        save()
        try? Stats.recomputePRs(in: context)

        let differs = template.map { differs(workout, from: $0) } ?? false
        let autoUpdate = differs && settings.alwaysUpdateTemplate
        if autoUpdate { updateTemplateFromWorkout(workout) }
        let number = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        return FinishSummary(workout: workout, duration: workout.duration(), volume: Stats.volume(workout),
                             prCount: Stats.prCount(workout), workoutNumber: number,
                             differsFromTemplate: differs, templateUpdated: autoUpdate)
    }

    /// Discards the active workout entirely ("Discard this workout?").
    func cancel() {
        guard let workout = activeWorkout else { return }
        setTimer(nil)
        activeWorkout = nil
        context.delete(workout)
        save()
    }

    /// Rewrites the workout's template (exercises, set values, rests) from the workout ("Update Values").
    func updateTemplateFromWorkout(_ workout: Workout) {
        guard let template = template(for: workout) else { return }
        for te in template.exercises { context.delete(te) }
        template.exercises.removeAll()
        for entry in workout.sortedEntries {
            let te = TemplateExercise(order: entry.order, exercise: entry.exercise, notes: entry.notes)
            template.exercises.append(te)
            for s in entry.sortedSets {
                te.sets.append(TemplateSet(order: s.order, type: s.type, weight: s.weight, reps: s.reps,
                                           seconds: s.seconds, restSeconds: s.restSeconds))
            }
        }
        save()
    }

    // MARK: Rest timer

    /// Ends the rest now and records the rest taken.
    func skipRest(now: Date = Date()) {
        recordRestTaken(now: now)
        setTimer(nil)
    }

    /// Adds or removes seconds (the +/- 15 s buttons).
    func adjustRest(by seconds: TimeInterval, now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.adjusted(by: seconds, now: now))
    }

    func pauseRest(now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.paused(at: now))
    }

    func resumeRest(now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.resumed(at: now))
    }

    // MARK: Private

    private func setTimer(_ new: RestTimerState?) {
        let old = restTimer
        restTimer = new
        timer.restTimerDidChange(from: old, to: new)
    }

    /// Saves the seconds since the running rest started on the set that owns it.
    private func recordRestTaken(now: Date) {
        guard let restTimer, let owner = restTimer.setID, let workout = activeWorkout else { return }
        let set = workout.entries.lazy.flatMap(\.sets).first { $0.id == owner }
        set?.restTakenSeconds = max(0, Int(now.timeIntervalSince(restTimer.startedAt)))
    }

    /// "90 lb x 8 (set 3 of 4)" for the next unchecked set of the same exercise, else of the next exercise.
    private func nextSetText(after set: SetEntry) -> String {
        guard let entry = set.workoutExercise else { return "" }
        let sets = entry.sortedSets
        if let next = sets.first(where: { $0.order > set.order && !$0.isCompleted }), let i = sets.firstIndex(where: { $0 === next }) {
            let p = placeholder(for: next)
            return "\(Fmt.set(weight: next.weight ?? p.weight, reps: next.reps ?? p.reps)) (set \(i + 1) of \(sets.count))"
        }
        if let nextEntry = entry.workout?.sortedEntries.first(where: { $0.order > entry.order }) {
            return nextEntry.exercise?.name ?? ""
        }
        return "Last set done"
    }

    private func template(for workout: Workout?) -> WorkoutTemplate? {
        guard let id = workout?.templateID else { return nil }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    private func differs(_ workout: Workout, from template: WorkoutTemplate) -> Bool {
        let entries = workout.sortedEntries, tes = template.sortedExercises
        guard entries.map({ $0.exercise?.name }) == tes.map({ $0.exercise?.name }) else { return true }
        for (entry, te) in zip(entries, tes) {
            let a = entry.sortedSets, b = te.sortedSets
            if a.count != b.count { return true }
            for (s, t) in zip(a, b) where s.type != t.type || s.weight != t.weight || s.reps != t.reps || s.restSeconds != t.restSeconds {
                return true
            }
        }
        return false
    }

    private func save() {
        do { try context.save() } catch { assertionFailure("Save failed: \(error)") }
    }
}
