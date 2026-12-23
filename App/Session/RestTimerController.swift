import Foundation
import GymCore
import SwiftData
import UIKit
import WidgetKit

/// Side effects of the rest timer. `WorkoutSession` owns the state; the controller reacts to every change.
@MainActor
protocol RestTimerController: AnyObject {
    /// The timer saved before the app was killed, if any.
    func loadPersisted() -> RestTimerState?
    /// Called on start, +/-, pause, resume (new != nil) and on skip/cancel/finish (new == nil).
    func restTimerDidChange(from old: RestTimerState?, to new: RestTimerState?)
    /// Its session was replaced (`WorkoutSession.retire`): stop listening, stay silent.
    func retire()
}

/// The app's controller: persists the timer in app-group defaults, keeps the "Rest complete" notification, the
/// foreground sound and the workout Live Activity in step with it, and reloads widgets when a workout ends.
///
/// The Live Activity also follows the workout itself (start, sets checked, finish, cancel): it re-syncs after every
/// save of the app's main context, so `WorkoutSession` needs no extra calls for that.
@MainActor
final class PersistingRestTimerController: RestTimerController {
    private let store: RestTimerStore
    private let feedback = RestFeedback()
    private var observers: [NSObjectProtocol] = []
    private var syncScheduled = false
    private var lastActiveWorkoutID: UUID?

    init(store: RestTimerStore = RestTimerStore()) {
        self.store = store
        feedback.install()
        let center = NotificationCenter.default
        // Saves arrive on the saving context's thread; only the app's main context matters (the importer saves in
        // the background). Its container is also the one lock-screen intents should write through.
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] note in
            guard Thread.isMainThread, let context = note.object as? ModelContext else { return }
            MainActor.assumeIsolated {
                guard context === context.container.mainContext else { return }
                // Not a context left over from before a restored backup reopened the store.
                if SharedStoreAccess.appContainer == nil { SharedStoreAccess.appContainer = context.container }
                guard context.container === SharedStoreAccess.appContainer else { return }
                self?.scheduleSync()
            }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            // Also schedules the running rest's notification if notifications were only just allowed.
            MainActor.assumeIsolated { self?.scheduleSync() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            WidgetCenter.shared.reloadAllTimelines()
        })
        observers.append(center.addObserver(forName: .gymlogExternalChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.feedback.arm(self.store.load())
            }
        })
        #if DEBUG
        SystemDebug.handleLaunchArguments(controller: self)
        #endif
    }

    func loadPersisted() -> RestTimerState? { store.load() }

    func retire() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        feedback.arm(nil)
    }

    func restTimerDidChange(from old: RestTimerState?, to new: RestTimerState?) {
        store.save(new)
        if new == nil, let old, !old.isFinished() { RestNotifications.cancel() } // one that ran out is about to fire
        feedback.arm(new)
        if old == nil, new != nil {
            // First rest timer ever: ask for notifications (schedules this rest again once allowed).
            Task { await RestNotifications.requestPermissionIfNeeded() }
        }
        // The notification and the Live Activity. No delay of its own: a tick's rest reaches here only with the tick's deferred save, after the animation
        // (WorkoutSession holds it), so leaving the app, Finish and Cancel always sync at once.
        scheduleSync()
    }

    /// One Live Activity sync per run-loop turn, after the caller's save (WorkoutSession changes the timer, then
    /// saves).
    private func scheduleSync() {
        guard !syncScheduled else { return }
        syncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.syncScheduled = false
            Task { await self.syncNow() }
        }
    }

    private func syncNow() async {
        guard let context = try? SharedStoreAccess.readContext() else { return }
        let timer = store.load()
        let progress = QuickSet.activeWorkout(in: context).map { QuickSet.progress(of: $0, in: context, timer: timer) }
        if lastActiveWorkoutID != nil, progress?.workoutID != lastActiveWorkoutID {
            WidgetCenter.shared.reloadAllTimelines() // a workout was finished or cancelled
        }
        lastActiveWorkoutID = progress?.workoutID
        await LiveActivitySync.sync(progress: progress, timer: timer)
    }
}
