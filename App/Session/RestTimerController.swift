import Foundation
import GymCore

/// Side effects of the rest timer. `WorkoutSession` owns the state; the controller reacts to every change.
@MainActor
protocol RestTimerController: AnyObject {
    /// The timer saved before the app was killed, if any.
    func loadPersisted() -> RestTimerState?
    /// Called on start, +/-, pause, resume (new != nil) and on skip/cancel/finish (new == nil).
    func restTimerDidChange(from old: RestTimerState?, to new: RestTimerState?)
}

/// Default controller: only persists the state in app-group defaults (widgets / Live Activity read it there).
@MainActor
final class PersistingRestTimerController: RestTimerController {
    private let store: RestTimerStore

    init(store: RestTimerStore = RestTimerStore()) { self.store = store }

    func loadPersisted() -> RestTimerState? { store.load() }

    func restTimerDidChange(from old: RestTimerState?, to new: RestTimerState?) {
        store.save(new)
        // HOOK(rest-timer agent): schedule / reschedule / remove the "Rest complete" local notification for
        // `new?.endsAt` (skip when paused), start / update / end the rest-timer Live Activity, and arm the
        // foreground haptic + sound + toast. Replace this class (or subclass the protocol) rather than editing callers.
    }
}
