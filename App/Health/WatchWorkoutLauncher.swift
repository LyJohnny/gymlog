import Foundation
import GymCore

/// Opens GymLog on the watch when a workout starts here, so the watch records it as a strength workout
/// (`HKHealthStore.startWatchApp`). Fire and forget: the workout is saved and on screen before this is called, and no
/// answer (or none at all) changes anything on the phone. When it may try: `WatchWakePolicy`.
///
/// Nothing here may call Health or the watch link itself: this runs on the main thread at every tick, before the tick is
/// saved. Health is only reached through `PhoneHealth`, what is known about the watch comes from `PhoneWatchBridge`.
@MainActor
final class WatchWorkoutLauncher {
    static let shared = WatchWorkoutLauncher()

    /// What he chose in Settings; nothing stored = on once Health is allowed.
    static let switchKey = "recordOnWatch"
    private static let askedKey = "healthAskedAtStart"

    private let health = PhoneHealth { WatchWorkoutLauncher.makeHealth() }
    private let defaults = GymStore.sharedDefaults
    private lazy var waker = WatchWaker(defaults: .standard, gate: { [weak self] in
        self?.gate ?? .off
    }, launch: { [weak self] deadline, done in
        self?.health.startWatchApp(before: deadline, done)
    }, refused: { [weak self] in
        self?.askOnce()
    })

    /// The active workout changed (started, resumed, ticked...). Returns at once.
    func workoutChanged(_ workout: Workout) {
        guard let stretch = WatchWakePolicy.Stretch(workout), !waker.isSettled(stretch) else { return }
        waker.note(stretch, startedAt: workout.resumedAt ?? workout.startedAt,
                   lastTick: workout.entries.flatMap(\.sets).compactMap(\.completedAt).max())
    }

    /// The watch, the switch or Health's permission changed: a stretch given up for that reason gets its chance at the next change.
    func reconsider() { waker.reconsider() }

    private var isWanted: Bool { defaults.object(forKey: Self.switchKey) as? Bool ?? true }

    private var gate: WatchWaker.Gate {
        guard isWanted else { return .off }
        #if DEBUG
        if Self.fake != nil { return .open }
        #endif
        return PhoneWatchBridge.shared.hasWatchApp.map { $0 ? .open : .off } ?? .unknown
    }

    // MARK: Permission

    /// The switch as shown; nil: no Health on this device.
    func switchState() async -> Bool? {
        let access = await health.access()
        guard access != .unavailable else { return nil }
        let isOn = isWanted && access == .allowed
        if isOn { waker.reconsider() }
        return isOn
    }

    /// The switch in Settings. Turning it on asks for Health if he was never asked. Returns where the switch is now.
    func setOn(_ on: Bool) async -> Bool {
        defaults.set(on, forKey: Self.switchKey)
        guard on else { return false }
        if await health.access() == .undecided { await health.request() }
        return await switchState() ?? false
    }

    /// Once, at the first workout with a watch around: Health may not be used because he was never asked.
    private func askOnce() {
        guard !defaults.bool(forKey: Self.askedKey), defaults.object(forKey: Self.switchKey) == nil else { return }
        Task {
            guard await health.access() == .undecided, !defaults.bool(forKey: Self.askedKey) else { return }
            defaults.set(true, forKey: Self.askedKey)
            await health.request()
            waker.reconsider()
            PhoneWatchBridge.shared.wakeWatchIfNeeded()
        }
    }

    // MARK: Tests

    #if DEBUG
    nonisolated private static let fake = UserDefaults.standard.string(forKey: "gymlogHealthFake")
    #endif

    nonisolated private static func makeHealth() -> HealthCalls {
        #if DEBUG
        if TestStore.isActive || fake != nil { return FakeHealth(mode: fake) }
        #endif
        return AppleHealth()
    }
}
