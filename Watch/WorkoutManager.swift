import Foundation
import HealthKit
import Observation

/// Runs an HKWorkoutSession (traditional strength training) while a workout is active, so the app stays in front and
/// shows heart rate. Everything else works without it (HealthKit unavailable or not allowed).
@MainActor @Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    private(set) var heartRate: Double?

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var runningFor: UUID?

    /// Starts for a workout id, or ends (saving to Health) when `workoutID` is nil.
    func sync(workoutID: UUID?, startedAt: Date?) {
        guard workoutID != runningFor else { return }
        if runningFor != nil { end() }
        if let workoutID, let startedAt { start(id: workoutID, startedAt: startedAt) }
    }

    private func start(id: UUID, startedAt: Date) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        runningFor = id
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        store.requestAuthorization(toShare: share, read: read) { [weak self] ok, _ in
            Task { @MainActor in
                guard let self, ok, self.runningFor == id, self.session == nil else { return }
                let config = HKWorkoutConfiguration()
                config.activityType = .traditionalStrengthTraining
                config.locationType = .indoor
                guard let session = try? HKWorkoutSession(healthStore: self.store, configuration: config) else { return }
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: self.store, workoutConfiguration: config)
                builder.delegate = self
                self.session = session
                self.builder = builder
                // Started on the phone earlier? Count from the real start (capped so a stale workout is not hours long).
                let start = max(startedAt, Date().addingTimeInterval(-3 * 3600))
                session.startActivity(with: start)
                builder.beginCollection(withStart: start) { _, _ in }
            }
        }
    }

    private func end() {
        runningFor = nil
        heartRate = nil
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        session.end()
        builder.endCollection(withEnd: Date()) { _, _ in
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
