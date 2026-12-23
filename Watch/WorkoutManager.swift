import Foundation
import GymCore
import HealthKit
import Observation

/// Runs an HKWorkoutSession (traditional strength training) while a workout is active, so the app stays in front and
/// shows heart rate. Everything else works without it (HealthKit unavailable or not allowed).
@MainActor @Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    private(set) var heartRate: Double?
    var isRunning: Bool { session != nil }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// The active stretch the running session covers (`HealthSessionPlan`).
    @ObservationIgnored private var runningFor: HealthStretch?

    /// One Health session per active stretch of the phone's workout: ends the running one at the pause / finish /
    /// switch and starts the next at its stretch start, so saved Health workouts never overlap or contain a pause.
    func sync(snapshot: WatchSnapshot, now: Date = Date()) {
        guard let step = HealthSessionPlan.step(running: runningFor, snapshot: snapshot, now: now) else { return }
        if runningFor != nil { end(at: step.endAt ?? now) }
        if let stretch = step.start, let startAt = step.startAt { start(stretch, at: startAt) }
    }

    private func start(_ stretch: HealthStretch, at start: Date) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        runningFor = stretch
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        store.requestAuthorization(toShare: share, read: read) { [weak self] ok, _ in
            Task { @MainActor in
                guard let self, ok, self.runningFor == stretch, self.session == nil else { return }
                let config = HKWorkoutConfiguration()
                config.activityType = .traditionalStrengthTraining
                config.locationType = .indoor
                guard let session = try? HKWorkoutSession(healthStore: self.store, configuration: config) else { return }
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: self.store, workoutConfiguration: config)
                builder.delegate = self
                self.session = session
                self.builder = builder
                // From the stretch start (already capped by HealthSessionPlan so a stale workout is not hours long).
                session.startActivity(with: start)
                builder.beginCollection(withStart: start) { _, _ in }
            }
        }
    }

    private func end(at endDate: Date) {
        runningFor = nil
        heartRate = nil
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        session.end()
        builder.endCollection(withEnd: endDate) { _, _ in
            builder.finishWorkout { _, _ in }
        }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let bpm = workoutBuilder.statistics(for: type)?.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        else { return }
        Task { @MainActor in self.heartRate = bpm }
    }
}
