import Foundation
import GymCore
import HealthKit
import WatchConnectivity

/// Opens GymLog on the watch when a workout starts here, so the watch records it as a strength workout
/// (`HKHealthStore.startWatchApp`). Fire and forget: the workout is saved and on screen before this is called, and no
/// answer (or none at all) changes anything on the phone. When it may try: `WatchWakePolicy`.
@MainActor
final class WatchWorkoutLauncher {
    static let shared = WatchWorkoutLauncher()

    /// What he chose in Settings; nothing stored = on once Health is allowed.
    static let switchKey = "recordOnWatch"
    private static let askedKey = "healthAskedAtStart"

    private let store = HKHealthStore()
    private let defaults = GymStore.sharedDefaults
    /// The first workout ever is waiting for his answer to the Health question.
    private var isAsking = false
    private lazy var waker = WatchWaker(defaults: .standard, isAllowed: { [weak self] in
        guard let self else { return false }
        return self.isOn && self.hasWatchApp
    }, launch: { [weak self] done in self?.wakeWatch(done) })

    /// The active workout changed (started, resumed, ticked...). Returns at once.
    func workoutChanged(_ workout: Workout) {
        guard let stretch = WatchWakePolicy.Stretch(workout), !waker.policy.isSettled(stretch) else { return }
        if askFirst(then: { [weak self] in self?.note(workout) }) { return }
        note(workout)
    }

    private func note(_ workout: Workout) {
        guard !workout.isDeleted, workout.modelContext != nil, let stretch = WatchWakePolicy.Stretch(workout) else { return }
        waker.note(stretch, startedAt: workout.resumedAt ?? workout.startedAt,
                   lastTick: workout.entries.flatMap(\.sets).compactMap(\.completedAt).max())
    }

    private var hasWatchApp: Bool {
        #if DEBUG
        if Self.fake != nil { return true }
        #endif
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return false }
        return WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    private func wakeWatch(_ done: @escaping @Sendable (Bool) -> Void) {
        #if DEBUG
        if let fake = Self.fake {
            NSLog("[health] fake watch start: \(fake)")
            if fake != "hang" { done(fake == "ok") }
            return
        }
        #endif
        let store = store
        // Off the main thread: even a call that blocks must not hold up a tap.
        DispatchQueue.global(qos: .userInitiated).async {
            let config = HKWorkoutConfiguration()
            config.activityType = .traditionalStrengthTraining
            config.locationType = .indoor
            store.startWatchApp(with: config) { ok, error in
                if let error { NSLog("[health] watch start: \(error.localizedDescription)") }
                done(ok)
            }
        }
    }

    // MARK: Permission

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var isAllowed: Bool {
        #if DEBUG
        if Self.isTest { return Self.fake != nil }
        #endif
        return Self.isAvailable && store.authorizationStatus(for: .workoutType()) == .sharingAuthorized
    }

    /// The switch as shown.
    var isOn: Bool { isAllowed && (defaults.object(forKey: Self.switchKey) as? Bool ?? true) }

    /// The switch in Settings. Turning it on asks for Health if he was never asked; `done` says where the switch is now.
    func setOn(_ on: Bool, done: @escaping @MainActor (Bool) -> Void) {
        defaults.set(on, forKey: Self.switchKey)
        guard on, !isAllowed else { return done(isOn) }
        ask { done(self.isOn) }
    }

    /// Once, at the first workout with a watch around. True: `then` runs after his answer.
    private func askFirst(then: @escaping @MainActor () -> Void) -> Bool {
        guard !isAsking, !defaults.bool(forKey: Self.askedKey), defaults.object(forKey: Self.switchKey) == nil, hasWatchApp,
              !Self.isTest, Self.isAvailable, store.authorizationStatus(for: .workoutType()) == .notDetermined else { return isAsking }
        isAsking = true
        defaults.set(true, forKey: Self.askedKey)
        ask {
            self.isAsking = false
            then()
        }
        return true
    }

    private func ask(_ done: @escaping @MainActor () -> Void) {
        guard !Self.isTest, Self.isAvailable else { return done() }
        store.requestAuthorization(toShare: [.workoutType()], read: []) { _, _ in Task { @MainActor in done() } }
    }

    // MARK: Tests

    /// UI tests never see the Health sheet. `-gymlogHealthFake ok|fail|hang`: Health allowed and a watch there, whose
    /// start works, fails, or never answers.
    #if DEBUG
    private static let isTest = TestStore.isActive || fake != nil
    private static let fake = UserDefaults.standard.string(forKey: "gymlogHealthFake")
    #else
    private static let isTest = false
    #endif
}
