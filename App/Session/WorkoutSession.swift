import Foundation
import GymCore
import Observation
import SwiftData
import UIKit

/// The single app-wide API for changing the active workout. Screens read models directly but mutate only through here.
@MainActor @Observable
final class WorkoutSession {
    struct FinishSummary: Identifiable {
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
        var id: PersistentIdentifier { workout.persistentModelID }
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let title: String
        /// "Next: 90 lb x 6 (set 4 of 4)", nil after the last set.
        let detail: String?
        var text: String { [title, detail].compactMap { $0 }.joined(separator: " ") }
    }

    /// The unfinished workout (`endedAt == nil`), restored from the store on launch.
    private(set) var activeWorkout: Workout?
    /// The running/paused rest timer, nil when not resting.
    private(set) var restTimer: RestTimerState?
    /// The active workout sheet is expanded (false = minimised bar above the tab bar).
    var isExpanded = false
    /// Summary of the workout just finished; the workout sheet shows it until Done.
    var presentedSummary: FinishSummary?
    /// Foreground "Rest complete" toast.
    private(set) var toast: Toast?
    /// End time picked in "Adjust Start/End Time" for the active workout; used by `finish` instead of now.
    var plannedEnd: Date?

    let context: ModelContext
    let settings: AppSettings
    private let timer: RestTimerController
    private var completionTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var changePosted = false
    /// Last time's sets per exercise for the active workout (history lookups are ~12 ms each and every render and set
    /// check asks several times). Dropped when the workout changes; deleted entries are re-fetched.
    private var previousCache: [PersistentIdentifier: [SetEntry]] = [:]
    private var externalObserver: NSObjectProtocol?

    init(context: ModelContext, settings: AppSettings = AppSettings(), timer: RestTimerController? = nil) {
        self.context = context
        self.settings = settings
        self.timer = timer ?? PersistingRestTimerController()
        var active = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil },
                                              sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        active.fetchLimit = 1
        activeWorkout = try? context.fetch(active).first
        isExpanded = activeWorkout != nil
        let saved = activeWorkout == nil ? nil : self.timer.loadPersisted()
        if let saved, saved.isFinished(), !saved.isPaused {
            // The rest ran out while the app was not running: it was taken in full.
            restTimer = saved
            set(id: saved.setID)?.restTakenSeconds = Int(saved.total)
            setTimer(nil)
            save()
        } else if let saved {
            restTimer = saved
            scheduleCompletion()
        } else {
            self.timer.restTimerDidChange(from: nil, to: nil)
        }
        // Lock-screen intents change the store and the timer behind our back.
        externalObserver = NotificationCenter.default.addObserver(forName: .gymlogExternalChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadRestTimerFromStore() }
        }
    }

    /// Re-reads the rest timer (app-group defaults) and the active workout from the store after something outside this
    /// session changed them (lock-screen Skip/Done intents), or when the app comes back to the foreground.
    func reloadRestTimerFromStore() {
        var active = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil },
                                              sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        active.fetchLimit = 1
        let workout = try? context.fetch(active).first
        if workout?.persistentModelID != activeWorkout?.persistentModelID { activeWorkout = workout; previousCache = [:] }
        // Set values need no refetch: intents write through the app's main context (SharedStoreAccess.appContainer).
        let stored = activeWorkout == nil ? nil : RestTimerStore().load()
        if stored != restTimer { restTimer = stored }
        scheduleCompletion()
        notifyChanged()
    }

    // MARK: Starting

    /// Starts a workout from a template (sets/rests copied, weight/reps left empty so the template values are placeholders). Returns the existing active workout unchanged if there is one.
    @discardableResult
    func start(template: WorkoutTemplate, now: Date = Date()) -> Workout {
        if let activeWorkout { isExpanded = true; return activeWorkout }
        let workout = Workout(name: template.name, startedAt: Workout.wholeSecond(now), templateID: template.id)
        context.insert(workout)
        for te in template.sortedExercises {
            let entry = WorkoutExercise(order: te.order, exercise: te.exercise, notes: te.notes)
            workout.entries.append(entry)
            for ts in te.sortedSets {
                entry.sets.append(SetEntry(order: ts.order, type: ts.type, seconds: ts.seconds, restSeconds: ts.restSeconds))
            }
        }
        begin(workout)
        return workout
    }

    /// Starts an empty workout named by time of day ("Evening Workout"). Returns the existing active workout if there is one.
    @discardableResult
    func startEmpty(now: Date = Date()) -> Workout {
        if let activeWorkout { isExpanded = true; return activeWorkout }
        let hour = Calendar.current.component(.hour, from: now)
        let name = hour < 12 ? "Morning Workout" : hour < 17 ? "Afternoon Workout" : "Evening Workout"
        let workout = Workout(name: name, startedAt: Workout.wholeSecond(now))
        context.insert(workout)
        begin(workout)
        return workout
    }

    /// Starts the template with this id (watch). Nil when it does not exist; the active workout when there is one.
    @discardableResult
    func start(templateID: UUID, now: Date = Date()) -> Workout? {
        if let activeWorkout { isExpanded = true; return activeWorkout }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == templateID })
        d.fetchLimit = 1
        guard let template = try? context.fetch(d).first else { return nil }
        return start(template: template, now: now)
    }

    /// "Perform again": a new workout with the same name, exercises, set types, values and rests as a past one.
    /// Returns the existing active workout unchanged if there is one.
    @discardableResult
    func start(repeating past: Workout, now: Date = Date()) -> Workout {
        if let activeWorkout { isExpanded = true; return activeWorkout }
        let workout = Workout(name: past.name, startedAt: Workout.wholeSecond(now), templateID: past.templateID)
        context.insert(workout)
        for (i, old) in past.sortedEntries.enumerated() {
            let entry = WorkoutExercise(order: i, exercise: old.exercise, notes: old.notes)
            workout.entries.append(entry)
            for (j, s) in old.sortedSets.enumerated() {
                entry.sets.append(SetEntry(order: j, type: s.type, weight: s.weight, reps: s.reps, distance: s.distance,
                                           seconds: s.seconds, restSeconds: s.restSeconds))
            }
        }
        begin(workout)
        return workout
    }

    private func begin(_ workout: Workout) {
        previousCache = [:]
        presentedSummary = nil
        plannedEnd = nil
        activeWorkout = workout
        isExpanded = true
        save()
    }

    // MARK: Workout edits

    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let activeWorkout, !trimmed.isEmpty else { return }
        activeWorkout.name = trimmed
        save()
    }

    func setNotes(_ notes: String) {
        activeWorkout?.notes = notes
        save()
    }

    func setStart(_ date: Date) {
        activeWorkout?.startedAt = date
        save()
        if let restTimer { setTimer(restTimer) } // refresh the elapsed time on the Live Activity
    }

    // MARK: Exercise edits

    /// Appends an exercise with as many empty sets as last time (at least 1), using last time's rests or the default rest.
    @discardableResult
    func addExercise(_ exercise: Exercise) -> WorkoutExercise? {
        guard let workout = activeWorkout else { return nil }
        let entry = WorkoutExercise(order: (workout.entries.map(\.order).max() ?? -1) + 1, exercise: exercise)
        workout.entries.append(entry)
        let previous = previousSets(for: exercise, in: workout)
        let fallbackRest = exercise.defaultRestSeconds ?? settings.defaultRest
        for i in 0..<max(1, previous.count) {
            entry.sets.append(SetEntry(order: i, restSeconds: i < previous.count ? previous[i].restSeconds : fallbackRest))
        }
        save()
        return entry
    }

    /// Swaps the exercise of an entry, keeping its sets and rests.
    func replaceExercise(_ entry: WorkoutExercise, with exercise: Exercise) {
        entry.exercise = exercise
        save()
    }

    /// Removes an exercise and its sets from the active workout.
    func removeExercise(_ entry: WorkoutExercise) {
        if let owner = restTimer?.setID, entry.sets.contains(where: { $0.id == owner }) { setTimer(nil) }
        activeWorkout?.entries.removeAll { $0 === entry }
        context.delete(entry)
        save()
    }

    func setNotes(_ notes: String, for entry: WorkoutExercise) {
        entry.notes = notes
        save()
    }

    /// "Set rest for all sets": every set of the exercise gets `seconds` (0 = off).
    func setRestForAll(_ entry: WorkoutExercise, seconds: Int) {
        for set in entry.sets { set.restSeconds = seconds }
        save()
    }

    // MARK: Set edits

    /// Appends a set copying the last set's weight, reps and rest ("+ Add Set (1:40)").
    @discardableResult
    func addSet(to entry: WorkoutExercise) -> SetEntry {
        let last = entry.sortedSets.last
        // An untouched last set only shows placeholders; copy what it shows, or the new set would come up blank.
        let shown = last.map { placeholder(for: $0) }
        let set = SetEntry(order: (last?.order ?? -1) + 1, type: last?.type == .warmup ? .normal : (last?.type ?? .normal),
                           weight: last?.weight ?? shown?.weight, reps: last?.reps ?? shown?.reps, seconds: last?.seconds,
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

    func setWeight(_ weight: Double?, for set: SetEntry) {
        set.weight = weight
        save()
    }

    func setReps(_ reps: Int?, for set: SetEntry) {
        set.reps = reps
        save()
    }

    func setRPE(_ rpe: Double?, for set: SetEntry) {
        set.rpe = rpe
        save()
    }

    func setType(_ type: SetType, for set: SetEntry) {
        set.type = type
        save()
    }

    /// The rest after one set (0 = off). Changing the running timer's own set does not restart it.
    func setRest(_ seconds: Int, for set: SetEntry) {
        set.restSeconds = seconds
        save()
    }

    /// Tap on "Previous": copies last time's values into the set.
    func copy(_ previous: SetEntry, into set: SetEntry) {
        set.weight = previous.weight
        set.reps = previous.reps
        save()
    }

    /// Dim placeholder values for each set of an entry, in order: the template's set at the same position, else last
    /// time's set at the same position. Compute once per exercise per render (it reads history).
    func placeholders(for entry: WorkoutExercise) -> [(weight: Double?, reps: Int?)] {
        entry.sortedSets.map { placeholder(for: $0) }
    }

    /// Same rule as the lock screen and watch (`QuickSet.placeholder`: the template's set at that position if it has
    /// values, else last time's set), but with last time's sets cached for the active workout.
    func placeholder(for set: SetEntry) -> (weight: Double?, reps: Int?) {
        guard let entry = set.workoutExercise, let exercise = entry.exercise,
              let index = entry.sortedSets.firstIndex(where: { $0.id == set.id }) else { return (nil, nil) }
        if let te = template(for: entry.workout)?.sortedExercises.first(where: { $0.exercise?.persistentModelID == exercise.persistentModelID }) {
            let sets = te.sortedSets
            if index < sets.count, sets[index].weight != nil || sets[index].reps != nil { return (sets[index].weight, sets[index].reps) }
        }
        let previous = previousSets(for: exercise, in: entry.workout)
        return index < previous.count ? (previous[index].weight, previous[index].reps) : (nil, nil)
    }

    /// Completed sets of the last finished workout with this exercise (the "Previous" column), cached.
    func previousSets(for exercise: Exercise, in workout: Workout?) -> [SetEntry] {
        let key = exercise.persistentModelID
        if let cached = previousCache[key], !cached.contains(where: { $0.isDeleted || $0.modelContext == nil }) { return cached }
        let sets = Stats.previousSets(for: exercise, excluding: workout ?? activeWorkout)
        previousCache[key] = sets
        return sets
    }

    /// Checks one set by id with optional typed values (watch). Idempotent: an already-checked set is left alone,
    /// never un-checked. False when the set is not in the active workout.
    @discardableResult
    func completeSet(id: UUID, weight: Double?, reps: Int?, now: Date = Date()) -> Bool {
        guard let set = set(id: id) else { return false }
        guard !set.isCompleted else { return true }
        if let weight { set.weight = weight }
        if let reps { set.reps = reps }
        toggleSetDone(set, now: now)
        return true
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
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if set.restSeconds > 0 {
                setTimer(timerState(seconds: TimeInterval(set.restSeconds), owner: set, now: now))
            } else {
                setTimer(nil)
            }
        }
        save()
    }

    // MARK: Finishing

    /// Ends the active workout: unfinished sets are discarded or completed with placeholders, PRs recomputed, template
    /// updated if `settings.alwaysUpdateTemplate` and it changed. Sets `presentedSummary` when `present`.
    /// A workout left with no sets is discarded (returns nil).
    @discardableResult
    func finish(discardUnfinished: Bool, present: Bool = true, now: Date = Date()) -> FinishSummary? {
        guard let workout = activeWorkout else { return nil }
        let end = plannedEnd ?? now
        recordRestTaken(now: now)
        setTimer(nil)
        for entry in workout.entries {
            let placeholders = placeholders(for: entry)
            for (i, set) in entry.sortedSets.enumerated() where !set.isCompleted {
                if discardUnfinished {
                    entry.sets.removeAll { $0.id == set.id }
                    context.delete(set)
                } else {
                    if set.weight == nil { set.weight = placeholders[i].weight }
                    if set.reps == nil { set.reps = placeholders[i].reps }
                    set.completedAt = end
                }
            }
            for (i, s) in entry.sortedSets.enumerated() { s.order = i }
        }
        for entry in workout.entries where entry.sets.isEmpty {
            workout.entries.removeAll { $0 === entry }
            context.delete(entry)
        }
        guard !workout.entries.isEmpty else { cancel(); return nil }
        workout.endedAt = max(end, workout.startedAt)
        activeWorkout = nil
        plannedEnd = nil
        let template = template(for: workout)
        template?.lastPerformedAt = workout.startedAt
        save()
        try? Stats.recomputePRs(for: workout.entries.compactMap(\.exercise), in: context)

        let differs = template.map { differs(workout, from: $0) } ?? false
        // Never silently on "Finish it and start new" (present == false), and never shrinking the template.
        let autoUpdate = differs && settings.alwaysUpdateTemplate && present
        if autoUpdate, let template { mergeCompletedSets(of: workout, into: template) }
        let number = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        let summary = FinishSummary(workout: workout, duration: workout.duration(), volume: Stats.volume(workout),
                                    prCount: Stats.prCount(workout), workoutNumber: number,
                                    differsFromTemplate: differs, templateUpdated: autoUpdate)
        if present { presentedSummary = summary } else { isExpanded = false }
        return summary
    }

    /// Discards the active workout entirely ("Discard this workout?").
    func cancel() {
        guard let workout = activeWorkout else { return }
        setTimer(nil)
        activeWorkout = nil
        plannedEnd = nil
        isExpanded = false
        context.delete(workout)
        save()
    }

    /// Closes the summary ("Done").
    func dismissSummary() {
        presentedSummary = nil
        isExpanded = false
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

    /// The "always update template values" path: copies weight, reps, type and rest of each completed set onto the
    /// template set at the same position, appends template sets only for completed sets beyond the template, and
    /// leaves every other template set and exercise as it was.
    private func mergeCompletedSets(of workout: Workout, into template: WorkoutTemplate) {
        var used = Set<PersistentIdentifier>()
        for entry in workout.sortedEntries {
            guard let te = template.sortedExercises.first(where: {
                !used.contains($0.persistentModelID) && $0.exercise?.persistentModelID == entry.exercise?.persistentModelID
            }) else { continue }
            used.insert(te.persistentModelID)
            let tSets = te.sortedSets
            for (i, s) in entry.sortedSets.enumerated() where s.isCompleted {
                if i < tSets.count {
                    let t = tSets[i]
                    t.weight = s.weight; t.reps = s.reps; t.type = s.type; t.restSeconds = s.restSeconds
                } else {
                    te.sets.append(TemplateSet(order: (te.sets.map(\.order).max() ?? -1) + 1, type: s.type, weight: s.weight,
                                               reps: s.reps, seconds: s.seconds, restSeconds: s.restSeconds))
                }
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
        let adjusted = restTimer.adjusted(by: seconds, now: now)
        if adjusted.isFinished(at: now) {
            // Adjusted down to 0 (also while paused, where nothing would ever end it): the rest is over.
            recordRestTaken(now: now)
            setTimer(nil)
        } else {
            setTimer(adjusted)
        }
    }

    func pauseRest(now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.paused(at: now))
    }

    func resumeRest(now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.resumed(at: now))
    }

    /// Back to the full length, running.
    func resetRest(now: Date = Date()) {
        guard let restTimer else { return }
        setTimer(restTimer.reset(now: now))
    }

    /// A timer not tied to a set (timer panel presets while not resting).
    func startManualRest(seconds: Int, now: Date = Date()) {
        guard activeWorkout != nil, seconds > 0 else { return }
        setTimer(timerState(seconds: TimeInterval(seconds), owner: nil, now: now))
    }

    // MARK: Private

    private func setTimer(_ new: RestTimerState?) {
        let old = restTimer
        restTimer = new
        timer.restTimerDidChange(from: old, to: new)
        scheduleCompletion()
        notifyChanged()
    }

    /// Posts `.gymlogSessionChanged` once per run-loop turn (a set check changes the timer and saves).
    private func notifyChanged() {
        guard !changePosted else { return }
        changePosted = true
        DispatchQueue.main.async { [weak self] in
            self?.changePosted = false
            NotificationCenter.default.post(name: .gymlogSessionChanged, object: nil)
        }
    }

    /// Watches the running timer's end date and fires `restDidComplete` when it passes. Recreated on every change.
    private func scheduleCompletion() {
        completionTask?.cancel()
        guard let watched = restTimer, !watched.isPaused else { return }
        completionTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.restTimer == watched else { return }
                let left = watched.remaining()
                if left <= 0 { self.restDidComplete(watched); return }
                try? await Task.sleep(for: .milliseconds(Int(min(left, 0.5) * 1000) + 1))
            }
        }
    }

    /// The rest ran out in the foreground: record it, clear the timer, haptic + toast (skipped when the app only
    /// noticed it long after, e.g. on return from the background where the notification already told him).
    private func restDidComplete(_ state: RestTimerState) {
        // A lock-screen/watch command may have replaced the timer behind our back (e.g. Done on the next set started a
        // new rest): never clear a timer we were not watching.
        guard RestTimerStore().load() == state else { reloadRestTimerFromStore(); return }
        let late = -state.endsAt.timeIntervalSinceNow
        set(id: state.setID)?.restTakenSeconds = Int(state.total)
        let next = nextSet(after: set(id: state.setID))
        setTimer(nil)
        save()
        guard late < 5 else { return }
        if settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        show(Toast(title: "Rest Complete!", detail: next.map { "Next: \($0.text)" }))
    }

    private func show(_ toast: Toast) {
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            // Short, like Strong's card: it dims the sheet, so it must never sit over the set rows for long.
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, self?.toast == toast else { return }
            self?.toast = nil
        }
    }

    func dismissToast() { toast = nil }

    private func timerState(seconds: TimeInterval, owner: SetEntry?, now: Date) -> RestTimerState {
        let next = nextSet(after: owner)
        return .start(seconds: seconds, now: now, setID: owner?.id,
                      exerciseName: next?.exerciseName ?? owner?.workoutExercise?.exercise?.name ?? "",
                      nextSetText: next?.text ?? (owner == nil ? "" : "Last set done"),
                      nextSetNumber: next?.number, setCount: next?.count,
                      workoutName: activeWorkout?.name, workoutStartedAt: activeWorkout?.startedAt)
    }

    /// The next unchecked set of the same exercise after `set`: "90 lb x 8 (set 3 of 4)" with placeholders filled in.
    /// When the exercise is done, the next exercise's first set.
    private func nextSet(after set: SetEntry?) -> (text: String, exerciseName: String, number: Int?, count: Int?)? {
        guard let set, let entry = set.workoutExercise, let index = entry.sortedSets.firstIndex(where: { $0.id == set.id })
        else { return nil }
        let p = placeholders(for: entry)
        let values = entry.sortedSets.enumerated().map { i, s in
            SetValues(type: s.type, weight: s.weight ?? p[i].weight, reps: s.reps ?? p[i].reps,
                      restSeconds: s.restSeconds, isCompleted: s.isCompleted)
        }
        let name = entry.exercise?.name ?? ""
        if let n = WorkoutLogic.nextSet(after: index, in: values) {
            return (WorkoutLogic.nextSetText(weight: n.values.weight, reps: n.values.reps, number: n.number, count: n.count),
                    name, n.number, n.count)
        }
        if let nextEntry = entry.workout?.sortedEntries.first(where: { $0.order > entry.order }),
           let first = nextEntry.sortedSets.first {
            let np = placeholders(for: nextEntry)[0]
            let nextName = nextEntry.exercise?.name ?? ""
            let text = "\(nextName) - " + WorkoutLogic.nextSetText(weight: first.weight ?? np.weight, reps: first.reps ?? np.reps,
                                                                   number: 1, count: nextEntry.sets.count)
            return (text, nextName, 1, nextEntry.sets.count)
        }
        return nil
    }

    private func set(id: UUID?) -> SetEntry? {
        guard let id, let workout = activeWorkout else { return nil }
        return workout.entries.lazy.flatMap(\.sets).first { $0.id == id }
    }

    /// Saves the seconds since the running rest started on the set that owns it.
    private func recordRestTaken(now: Date) {
        guard let restTimer, let owner = set(id: restTimer.setID) else { return }
        owner.restTakenSeconds = max(0, Int(min(now.timeIntervalSince(restTimer.startedAt), restTimer.total + 3600)))
    }

    func template(for workout: Workout?) -> WorkoutTemplate? {
        guard let id = workout?.templateID else { return nil }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    private func differs(_ workout: Workout, from template: WorkoutTemplate) -> Bool {
        let w = workout.sortedEntries.map { e in
            (e.exercise?.name, e.sortedSets.map { SetValues(type: $0.type, weight: $0.weight, reps: $0.reps, restSeconds: $0.restSeconds) })
        }
        let t = template.sortedExercises.map { e in
            (e.exercise?.name, e.sortedSets.map { SetValues(type: $0.type, weight: $0.weight, reps: $0.reps, restSeconds: $0.restSeconds) })
        }
        return WorkoutLogic.differs(w, from: t)
    }

    private func save() {
        do { try context.save() } catch { assertionFailure("Save failed: \(error)") }
        notifyChanged()
    }
}
