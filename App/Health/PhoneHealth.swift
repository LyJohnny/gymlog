import Foundation
import GymCore
import HealthKit

/// Whether GymLog may save workouts in Health.
enum HealthAccess: Sendable { case unavailable, undecided, refused, allowed }

/// The calls the phone makes into Health. Any of them can block its thread for as long as the health service hangs (17 s
/// were measured right after a restart), so only `PhoneHealth` makes them, on its own queue.
protocol HealthCalls {
    func access() -> HealthAccess
    /// Shows Apple's sheet when he was never asked.
    func request(_ done: @escaping @Sendable () -> Void)
    func startWatchApp(_ done: @escaping @Sendable (Bool) -> Void)
}

/// Health, never on the main thread. One serial queue: a hanging service holds up one thread and nothing else.
final class PhoneHealth: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.johnnyly.gymlog.health", qos: .userInitiated)
    /// Made and used on `queue` only: creating the Health store is a call into Health too.
    private lazy var calls = makeCalls()
    private let makeCalls: @Sendable () -> HealthCalls

    init(_ makeCalls: @escaping @Sendable () -> HealthCalls) { self.makeCalls = makeCalls }

    func access() async -> HealthAccess {
        await withCheckedContinuation { waiting in queue.async { waiting.resume(returning: self.calls.access()) } }
    }

    func request() async {
        await withCheckedContinuation { waiting in queue.async { self.calls.request { waiting.resume() } } }
    }

    /// `deadline`: an answer after that is too late, the workout may be long over: the watch is not woken any more.
    func startWatchApp(before deadline: Date, _ done: @escaping @Sendable (WatchWaker.Result) -> Void) {
        queue.async {
            guard self.calls.access() == .allowed else { return done(.refused) }
            guard Date() < deadline else { return done(.failed) }
            self.calls.startWatchApp { done($0 ? .worked : .failed) }
        }
    }
}

struct AppleHealth: HealthCalls {
    private let store = HKHealthStore()

    func access() -> HealthAccess {
        guard HKHealthStore.isHealthDataAvailable() else { return .unavailable }
        switch store.authorizationStatus(for: .workoutType()) {
        case .sharingAuthorized: return .allowed
        case .notDetermined: return .undecided
        default: return .refused
        }
    }

    func request(_ done: @escaping @Sendable () -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else { return done() }
        store.requestAuthorization(toShare: [.workoutType()], read: []) { _, _ in done() }
    }

    func startWatchApp(_ done: @escaping @Sendable (Bool) -> Void) {
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        store.startWatchApp(with: config) { ok, error in
            if let error { NSLog("[health] watch start: \(error.localizedDescription)") }
            done(ok)
        }
    }
}

#if DEBUG
/// UI tests never see the Health sheet. `-gymlogHealthFake ok|fail|hang`: allowed, and the start of the watch app works,
/// fails, or never answers. `freeze`: every call blocks its thread for good, as with a frozen health service. nil: refused.
struct FakeHealth: HealthCalls {
    let mode: String?

    func access() -> HealthAccess {
        freeze()
        return mode == nil ? .refused : .allowed
    }

    func request(_ done: @escaping @Sendable () -> Void) {
        freeze()
        done()
    }

    func startWatchApp(_ done: @escaping @Sendable (Bool) -> Void) {
        freeze()
        NSLog("[health] fake watch start: \(mode ?? "-")")
        if mode != "hang" { done(mode == "ok") }
    }

    private func freeze() { if mode == "freeze" { DispatchSemaphore(value: 0).wait() } }
}
#endif
