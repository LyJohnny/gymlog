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
        /// Merging the completed sets into the template would change it (TemplateMerge.mergeIntoTemplate dry run).
        let wouldUpdateTemplate: Bool
        /// The template was updated automatically (AppSettings.alwaysUpdateTemplate) and the merge changed something.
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

    /// The active workout (unfinished and not paused: `QuickSet.activeWorkout`), restored from the store on launch.
    /// Paused workouts are never active; they wait on the Start screen (`WorkoutPause`).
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
    /// Kept in app-group defaults (`PlannedEndStore`) so a relaunch before Finish keeps it; nil clears it.
    var plannedEnd: Date? {
        didSet {
            if let plannedEnd, let id = activeWorkout?.id { PlannedEndStore().save(plannedEnd, for: id) }
            else if plannedEnd == nil { PlannedEndStore().clear() }
        }
    }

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
        SaveFailures.shared.start() // before the first save here; iOS also starts the app without a screen
        // Never two active workouts: a leftover second one (crash mid-switch) is paused, the newest stays active.
        if WorkoutPause.enforceSingleActive(in: context) > 0 { context.saveOrReport() }
        activeWorkout = QuickSet.activeWorkout(in: context)
        #if DEBUG
        SafetyDebug.ageWorkoutIfAsked(activeWorkout, in: context)
        SafetyDebug.start()
        #endif
        isExpanded = activeWorkout != nil
        plannedEnd = activeWorkout.flatMap { PlannedEndStore().load(for: $0.id) }
        let saved = activeWorkout == nil ? nil : self.timer.loadPersisted()
        reportedTimer = saved
        if let saved, !keepsRestored(saved) {
            // Its tick never reached the disk (killed inside the deferred save): drop it and its notification.
            restTimer = saved
            setTimer(nil)
        } else if let saved, saved.isFinished(), !saved.isPaused {
            // The rest ran out while the app was not running: it was taken in full.
            restTimer = saved
            recordRestTaken(now: Date())
            setTimer(nil)
            save(edited: false)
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

    /// The store was replaced and a new session opened: this one must never react to anything again, even if some
    /// torn-down screen still holds it (two sessions would both end a rest, play its sound and save).
    func retire() {
        if let externalObserver { NotificationCenter.default.removeObserver(externalObserver) }
        externalObserver = nil
        completionTask?.cancel()
        toastTask?.cancel()
        pendingSave?.cancel()
        timer.retire()
        SaveFailures.shared.stop() // its changes belong to the store that was replaced
    }

    /// Re-reads the rest timer (app-group defaults) and the active workout from the store after something outside this
    /// session changed them (lock-screen Skip/Done intents), or when the app comes back to the foreground.
    func reloadRestTimerFromStore() {
        let workout = QuickSet.activeWorkout(in: context)
        if workout?.persistentModelID != activeWorkout?.persistentModelID { activeWorkout = workout; previousCache = [:] }
        // Set values need no refetch: intents write through the app's main context (SharedStoreAccess.appContainer).
        // A tick still waiting for its save holds its rest in memory only: save first so the store is current.
        if deferred.isPending { save() }
        let stored = activeWorkout == nil ? nil : RestTimerStore().load()
        reportedTimer = stored
        if stored != restTimer { restTimer = stored }
        if let stored, !keepsRestored(stored) { setTimer(nil) }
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
        TemplateMerge.populate(workout, from: template)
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
        TemplateMerge.populate(workout, repeating: past, template: template(for: past))
        begin(workout)
        return workout
    }

    // MARK: Pausing

    /// Pauses the active workout to come back to it later: it stops being active, its rest timer is cancelled
    /// everywhere (store, notification, Live Activity, watch via the snapshot) and paused time stops counting.
    /// No-op when nothing is active (pausing twice changes nothing).
    func pause(now: Date = Date()) {
        guard let workout = activeWorkout else { return }
        recordRestTaken(now: now)
        setTimer(nil)
        // A planned end ("Adjust Start/End Time") earlier than now is kept as the pause moment, so finishing it from
        // the Start screen later still ends it there. A forgotten workout stopped at its last set, not today.
        WorkoutPause.pause(workout, now: WorkoutPause.pauseMoment(planned: plannedEnd ?? forgottenEnd(now: now)?.date, now: now))
        activeWorkout = nil
        plannedEnd = nil
        isExpanded = false
        previousCache = [:]
        save()
    }

    /// Makes a paused workout active again with everything intact; no rest timer is restarted. False (nothing
    /// changed) when it is not paused any more, or another workout is active (pause or finish that one first).
    @discardableResult
    func resume(_ workout: Workout, now: Date = Date()) -> Bool {
        guard activeWorkout == nil, !workout.isDeleted, workout.isPaused else { return false }
        WorkoutPause.resume(workout, now: now)
        begin(workout)
        return true
    }

    /// Deletes a paused workout ("Discard"). Never touches the active one.
    func discardPaused(_ workout: Workout) {
        guard !workout.isDeleted, workout.isPaused else { return }
        context.delete(workout)
        save()
    }

    private func begin(_ workout: Workout) {
        previousCache = [:]
        presentedSummary = nil
        plannedEnd = nil
        activeWorkout = workout
        isExpanded = true
        Haptics.start()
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
        TemplateMerge.replaceExercise(entry, with: exercise)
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

    /// `commit: false` (unused since the keypad went back to saving every digit; see HANDOFF): the value is set in memory only, so typing "102.5" is not five saves, Live
    /// Activity refreshes and watch pushes. `commitPendingEdits()` saves it when focus moves, the keypad closes or the
    /// app leaves the foreground; checking the set or any other session change saves it too.
    func setWeight(_ weight: Double?, for set: SetEntry, commit: Bool = true) {
        set.weight = weight
        if commit { save() }
    }

    func setReps(_ reps: Int?, for set: SetEntry, commit: Bool = true) {
        set.reps = reps
        if commit { save() }
    }

    /// Saves values typed with `commit: false` and a tick still waiting for its deferred save (`saveSoon`), if any.
    /// Runs on focus changes and when the app leaves the foreground; a pending deferred save is run now, not skipped
    /// (pass 10 verifier), which also reports a held rest timer (store, notification, Live Activity).
    func commitPendingEdits() {
        guard deferred.mustSaveOnLeavingForeground(hasChanges: context.hasChanges) else { return }
        save(edited: false)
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

    /// Dim placeholder values for each set of an entry, in order (`placeholder(for:)` per set). Compute once per
    /// exercise per render (it reads history).
    func placeholders(for entry: WorkoutExercise) -> [(weight: Double?, reps: Int?)] {
        entry.sortedSets.map { placeholder(for: $0) }
    }

    /// Same rule as the lock screen and watch (`TemplateMerge.placeholder`: the set's OWN template set if it has values,
    /// else last time's set at that position), with last time's sets cached for the active workout.
    func placeholder(for set: SetEntry) -> (weight: Double?, reps: Int?) {
        guard let entry = set.workoutExercise, let exercise = entry.exercise else { return (nil, nil) }
        return TemplateMerge.placeholder(for: set, template: template(for: entry.workout),
                                         previous: previousSets(for: exercise, in: entry.workout))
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
    /// `haptics: false` when the caller already played the tick (the check button plays it before anything else).
    /// `saveAfterAnimation` (the check button): the change is saved ~0.35 s later instead of in the tap, see
    /// `saveSoon`. `startsRest: false` (the check button): a tick leaves the rest timer alone; the button calls
    /// `startRest(after:now:)` a moment later (`Motion.restDelay`), as the reference does.
    func toggleSetDone(_ set: SetEntry, now: Date = Date(), haptics: Bool = true, saveAfterAnimation: Bool = false,
                       startsRest: Bool = true) {
        // Armed before the changes so a timer change below waits for the same save as the tick.
        if saveAfterAnimation { saveSoon() }
        if set.isCompleted {
            if haptics { Haptics.uncheck() }
            set.completedAt = nil
            if restTimer?.setID == set.id { setTimer(nil) }
        } else {
            let p = placeholder(for: set)
            if set.weight == nil { set.weight = p.weight }
            if set.reps == nil { set.reps = p.reps }
            set.completedAt = now
            recordRestTaken(now: now)
            if haptics { Haptics.check() }
            if startsRest { startRest(after: set, now: now, save: false) }
        }
        if !saveAfterAnimation { save() }
    }

    /// The rest that follows a checked set: its own rest time from `now` (the tick), or no timer when its rest is off.
    /// Nothing happens if the set was unchecked or removed in the meantime.
    func startRest(after set: SetEntry, now: Date, save shouldSave: Bool = true) {
        guard !set.isDeleted, set.isCompleted, set.workoutExercise?.workout === activeWorkout else { return }
        if set.restSeconds > 0 {
            setTimer(timerState(seconds: TimeInterval(set.restSeconds), owner: set, now: now))
        } else {
            setTimer(nil)
        }
        if shouldSave { saveSoon() }
    }

    // MARK: Finishing

    /// Where `finish` ends the active workout when it was forgotten (`ForgottenWorkout`: nothing for over 3 hours); nil =
    /// now, as always. The Finish button offers it as the default.
    func forgottenEnd(now: Date = Date()) -> ForgottenWorkout.End? {
        activeWorkout.flatMap { ForgottenWorkout.end(of: $0, planned: plannedEnd, lastEdit: LastEditStore().load(for: $0.id), now: now) }
    }

    /// Ends the active workout, or `paused` (a paused workout finished from the Start screen without resuming it; it
    /// ends at the moment it was paused): unfinished sets are discarded or completed with placeholders, PRs
    /// recomputed, template updated if `settings.alwaysUpdateTemplate` and it changed. Sets `presentedSummary` when
    /// `present`. A workout left with no sets is discarded (returns nil). Nil when there is nothing to finish
    /// (already finished, deleted, or `paused` is not paused), so a second call is harmless. A forgotten workout ends at
    /// its last set (`forgottenEnd`) on every path; `endNow` is his "End now".
    @discardableResult
    func finish(_ paused: Workout? = nil, discardUnfinished: Bool, endNow: Bool = false, present: Bool = true,
                now: Date = Date()) -> FinishSummary? {
        guard let workout = paused ?? activeWorkout, !workout.isDeleted, workout.endedAt == nil else { return nil }
        if paused != nil, !workout.isPaused { return nil }
        let isActive = workout === activeWorkout
        let forgotten = isActive && !endNow ? forgottenEnd(now: now)?.date : nil
        let end = WorkoutPause.finishEnd(for: workout, planned: isActive ? plannedEnd ?? forgotten : nil, now: now)
        if isActive {
            recordRestTaken(now: now)
            setTimer(nil)
        }
        if !discardUnfinished {
            for entry in workout.entries {
                let placeholders = placeholders(for: entry)
                for (i, set) in entry.sortedSets.enumerated() where !set.isCompleted {
                    // A blank set (nothing typed or shown) is not completed: it is dropped with the discarded ones.
                    if WorkoutLogic.isBlank(set, placeholder: placeholders[i]) { continue }
                    if set.weight == nil { set.weight = placeholders[i].weight }
                    if set.reps == nil { set.reps = placeholders[i].reps }
                    set.completedAt = end
                }
            }
        }
        // Discarding keeps each set's template origin, so the merge below never shifts values onto the wrong set.
        TemplateMerge.discardUnfinished(workout, in: context)
        guard !workout.entries.isEmpty else {
            if isActive { cancel() } else { context.delete(workout); save() }
            return nil
        }
        if isActive {
            activeWorkout = nil
            plannedEnd = nil
        }
        previousCache = [:] // the finished workout may now be another exercise's "Previous"
        // One close + merge for every finish path (sheet, Start's paused list, "Finish it and start new", watch): by
        // origin, never removing anything, never over a template a later-ended workout already updated.
        let outcome = WorkoutFinish.close(workout, at: end, template: template(for: workout),
                                          alwaysUpdateTemplate: settings.alwaysUpdateTemplate)
        save()
        do { try Stats.recomputePRs(for: workout.entries.compactMap(\.exercise), in: context) } catch {
            NSLog("[finish] PR pass failed: \(error)")
            context.saveOrReport()
        }
        let wouldUpdate = outcome.wouldUpdateTemplate, autoUpdate = outcome.templateUpdated
        let number = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        let summary = FinishSummary(workout: workout, duration: workout.duration(), volume: Stats.volume(workout),
                                    prCount: Stats.prCount(workout), workoutNumber: number,
                                    wouldUpdateTemplate: wouldUpdate, templateUpdated: autoUpdate)
        NotificationCenter.default.post(name: .gymlogWorkoutFinished, object: nil) // backup
        if present { presentedSummary = summary; Haptics.success() } else if isActive { isExpanded = false }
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

    /// "Update Values" on the summary prompt: the same origin-based merge as the automatic path.
    func updateTemplateFromWorkout(_ workout: Workout) {
        guard let template = template(for: workout) else { return }
        TemplateMerge.mergeIntoTemplate(workout, into: template)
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
        restTimer = new
        // While a tick's save is pending the change stays in memory (the UI shows it); `save()` reports it, so the
        // stored rest never runs ahead of the stored tick.
        if deferred.timerChanged() { reportTimer() }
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
        if deferred.isPending { save() }
        guard RestTimerStore().load() == state else { reloadRestTimerFromStore(); return }
        let late = -state.endsAt.timeIntervalSinceNow
        recordRestTaken(now: Date())
        let next = nextSet(after: set(id: state.setID))
        setTimer(nil)
        save(edited: false)
        guard late < 5 else { return }
        if settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        show(Toast(title: "Rest Complete!", detail: next.map { "Next: \($0.text)" }))
    }

    private func show(_ toast: Toast) {
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            // Short, like the reference's card (measured pass 10: ~1.47 s on screen at 60 fps): it dims the sheet, so it
            // must never sit over the set rows for long.
            try? await Task.sleep(for: .seconds(1.5))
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
                      workoutName: activeWorkout?.name, workoutStartedAt: activeWorkout?.clockStart(now: now))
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

    /// Saves the time rested so far on the set that owns the rest (`QuickSet.restTaken`, also what the lock screen uses).
    private func recordRestTaken(now: Date) {
        guard let restTimer, let owner = set(id: restTimer.setID) else { return }
        owner.restTakenSeconds = QuickSet.restTaken(restTimer, now: now)
    }

    func template(for workout: Workout?) -> WorkoutTemplate? {
        guard let id = workout?.templateID else { return nil }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    private var pendingSave: Task<Void, Never>?
    private var deferred = DeferredSave()
    /// The rest timer last handed to the controller (stored in the App Group, notification, Live Activity).
    private var reportedTimer: RestTimerState?

    private func reportTimer() {
        let old = reportedTimer
        reportedTimer = restTimer
        timer.restTimerDidChange(from: old, to: restTimer)
    }

    /// A restored rest (launch, return to the foreground) is kept only if its set is still checked (`RestRestore`).
    private func keepsRestored(_ state: RestTimerState) -> Bool {
        RestRestore.keep(state, ownerCompleted: state.setID.map { set(id: $0)?.isCompleted ?? false })
    }

    /// Saves once the tick animation is over (pass 10; the check button only). Saving in the tap put the save itself
    /// (~10-15 ms in the simulator) and the refresh it sets off in the pages under the sheet (History re-fetching
    /// ~1,350 workouts, Start's cards) into the tick's first frames. Any other save in the meantime saves this change
    /// too (and cancels this one), and leaving the app saves pending changes (`commitPendingEdits` on scene phase), so
    /// a tick is on disk within 0.35 s. A fixed deadline (`DeferredSave`): ticking again before it never pushes it
    /// back, and a rest timer started meanwhile is stored with that save, not before it.
    private func saveSoon() {
        guard let deadline = deferred.requestSave(now: Date()) else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            self.save()
        }
    }

    /// Every session change saves at once (a tick: within 0.35 s, `saveSoon`); a failure shows the "Couldn't save"
    /// banner and is tried again (`saveOrReport`, `SaveFailures`). `edited: false`: the app saved, he changed nothing.
    private func save(edited: Bool = true) {
        if edited, let activeWorkout { LastEditStore().save(Date(), for: activeWorkout.id) }
        pendingSave?.cancel()
        pendingSave = nil
        context.saveOrReport()
        if deferred.didSave() { reportTimer() }
        notifyChanged()
    }
}
