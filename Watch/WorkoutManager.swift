import Foundation
import GymCore
import HealthKit
import Observation
import os
import WatchKit

/// Runs the Health workout (traditional strength training) that belongs to the phone's workout: the app stays in front,
/// heart rate shows, the rings count. The rules are `HealthRecorder`; this carries them out. It needs no screen (the
/// phone can start it in the background), and everything else in the app works without it.
@MainActor @Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    private(set) var heartRate: Double?
    /// The system says our session is on (from its own state changes, not from what was asked for).
    private(set) var isRunning = false

    /// One system session with its builder.
    private final class Recording {
        let session: HKWorkoutSession
        let builder: HKLiveWorkoutBuilder
        let createdAt = Date()
        /// `.stopped` or `.ended` was reported.
        var isStopped = false
        var wasRunning = false
        /// We are ending it: what the system reports now is the answer to that, not news.
        var isEnding = false

        init(_ session: HKWorkoutSession) {
            self.session = session
            builder = session.associatedWorkoutBuilder()
        }
    }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var current: Recording?
    @ObservationIgnored private var recorder: HealthRecorder {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(recorder), forKey: Self.key) }
    }
    /// Session work runs one step after the other: a new session starts only once the last one is saved.
    @ObservationIgnored private var steps: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var isRecovering = false
    @ObservationIgnored private var isAsking = false
    /// watchOS refused a start in the background: wait for the next wake or until the app is in front, instead of asking at
    /// every snapshot.
    @ObservationIgnored private var needsForeground = false
    /// When the phone last woke the app: only then may it start a session in the background.
    @ObservationIgnored private var wokenAt = Date.distantPast
    /// Whether GymLog may save workouts, as last read; nil: not read yet. Reading it can block for as long as Health hangs,
    /// so it is never read on the main thread (`readAccess`).
    @ObservationIgnored private var access: HKAuthorizationStatus?
    @ObservationIgnored private var isReading = false
    /// What waits for the read in flight.
    @ObservationIgnored private var afterRead: [(WorkoutManager) -> Void] = []
    @ObservationIgnored private let log = Logger(subsystem: "com.johnnyly.gymlog.watchkitapp", category: "health")

    private static let key = "healthRecorder"
    /// Health answers in well under a second; after this the next step goes on without it.
    private static let patience: TimeInterval = 10
    /// Woken: how long the phone's snapshot gets to arrive before the session starts without it.
    private static let wakeWait: TimeInterval = 4

    override init() {
        recorder = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(HealthRecorder.self, from: $0) } ?? HealthRecorder()
        super.init()
    }

    // MARK: Events

    /// Once per launch, with or without a screen: picks up a session a crash left behind, then follows the snapshots.
    func launch() {
        guard !isAutomated, follower == nil else { return }
        readAccess()
        if recorder.mayNeedRecovery { recover() }
        follower = Task { [weak self] in
            for await _ in Observations({ WatchStore.shared.snapshot }) { self?.sync() }
        }
    }

    /// The phone started a workout and woke this app. Its snapshot usually arrives within a moment; if not, the session
    /// starts anyway, because only a running session keeps the app awake to receive it.
    func woken() {
        guard !isAutomated else { return }
        needsForeground = false
        wokenAt = Date()
        launch()
        // Read again: he may have allowed it in Settings since. A read slower than the wait below still starts the session,
        // but only shortly after the wake: the snapshot, when there is one, comes first and backdates the start.
        readAccess { manager in
            let waited = Date().timeIntervalSince(manager.wokenAt)
            if waited >= Self.wakeWait, waited < 30 { manager.startFromWake() }
        }
        sync()
        Task {
            for _ in 0..<Int(Self.wakeWait * 5) where recorder.isRunning == false { try? await Task.sleep(for: .milliseconds(200)) }
            startFromWake()
        }
    }

    /// Starts the session of a wake, with or without a snapshot; nothing when one runs already (`HealthRecorder.woken`).
    private func startFromWake() {
        guard mayStart() else { return }
        perform(recorder.woken(WatchStore.shared.snapshot))
    }

    func becameActive() {
        guard !isAutomated else { return }
        needsForeground = false
        readAccess { $0.askIfNeeded() } // now, not in the middle of the first set
        sync()
    }

    /// watchOS says this app crashed in a session. Normally `launch` is on it already; this is for a session the recorder
    /// knows nothing about.
    func crashReported() {
        guard !isAutomated, !recorder.mayNeedRecovery else { return }
        recover()
    }

    /// HealthKit hands back the session of a crashed app, or nil.
    private func recover() {
        guard !isRecovering, current == nil, HKHealthStore.isHealthDataAvailable() else { return }
        isRecovering = true
        Task {
            let found = Found()
            _ = await Bounded.run(seconds: Self.patience) { done in
                store.recoverActiveWorkoutSession { session, _ in
                    found.session = session
                    done(session != nil)
                }
            }
            isRecovering = false
            resume(found.session)
            sync()
        }
    }

    private final class Found: @unchecked Sendable { var session: HKWorkoutSession? }

    private func resume(_ session: HKWorkoutSession?) {
        guard let session else { // over for good: the snapshot may start a new one
            log.info("nothing to recover")
            recorder.forget()
            return
        }
        log.info("recovered a session, state \(session.state.rawValue)")
        let recording = Recording(session)
        recording.isStopped = session.state == .stopped || session.state == .ended
        attach(recording)
        if let save = recorder.closing { // it crashed while saving
            recorder.forgetRunning()
            perform([.end(save)])
        } else if !recorder.isRunning {
            perform([.discard])
        } else if recording.isStopped {
            perform(recorder.lost(recorded: .infinity, now: session.endDate ?? Date()))
        } else {
            isRunning = true
            recording.wasRunning = true
            startClock()
        }
    }

    // MARK: Following the phone

    private func sync() {
        guard !isRecovering else { return }
        // Permission and background only matter for a start; what runs must always be able to end. The phone's word on how
        // it ended comes before the cap.
        if recorder.isRunning || mayStart() { perform(recorder.update(WatchStore.shared.snapshot)) }
        perform(recorder.tick())
    }

    private func mayStart() -> Bool {
        guard !isRecovering, !needsForeground, HKHealthStore.isHealthDataAvailable() else { return false }
        // Woken, the snapshot can be here before `handle` is called; watchOS refuses a session started in between.
        guard WKApplication.shared().applicationState != .background || Date().timeIntervalSince(wokenAt) < 30 else { return false }
        guard let access else {
            readAccess()
            return false
        }
        if access == .sharingAuthorized { return true }
        if WatchStore.shared.snapshot.active != nil { askIfNeeded() }
        return false
    }

    /// Reads `access` off the main thread, then `then`. Once it is allowed, follows the snapshot right away.
    private func readAccess(then: ((WorkoutManager) -> Void)? = nil) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        if let then { afterRead.append(then) }
        guard !isReading else { return }
        isReading = true
        let store = store
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = store.authorizationStatus(for: .workoutType())
            Task { @MainActor in
                guard let self else { return }
                let wasAllowed = self.access == .sharingAuthorized
                self.isReading = false
                self.access = status
                // The snapshot first (it knows when the workout began), then what waited for this read.
                if status == .sharingAuthorized, !wasAllowed { self.sync() }
                let waiting = self.afterRead
                self.afterRead = []
                waiting.forEach { $0(self) }
            }
        }
    }

    /// Asks once; HealthKit shows nothing when he has already answered. Nothing waits for the answer.
    private func askIfNeeded() {
        guard !isAsking, access == .notDetermined else { return }
        isAsking = true
        store.requestAuthorization(toShare: [.workoutType()], read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]) { [weak self] _, _ in
            Task { @MainActor in
                self?.isAsking = false
                // Still not answered (sheet closed): not again before the app is opened again.
                self?.readAccess()
            }
        }
    }

    private func startClock() {
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while let self, self.recorder.isRunning {
                try? await Task.sleep(for: .seconds(60))
                self.perform(self.recorder.tick())
            }
            self?.clock = nil
        }
    }

    // MARK: Session

    private func perform(_ actions: [HealthRecorder.Action]) {
        for action in actions {
            log.info("\(String(describing: action), privacy: .public)")
            if action.endsSession { current?.isEnding = true }
            switch action {
            case let .start(date): enqueue { self.start(at: date) }
            case let .end(save): enqueue { await self.save(save) }
            case .discard: enqueue { self.discard() }
            case let .delete(id): enqueue { Task { await self.delete(id) } }
            }
        }
        if recorder.isRunning { startClock() }
    }

    private func enqueue(_ step: @escaping @MainActor () async -> Void) {
        steps = Task { [steps] in
            await steps?.value
            await step()
        }
    }

    private func attach(_ recording: Recording) {
        recording.session.delegate = self
        recording.builder.delegate = self
        recording.builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: recording.session.workoutConfiguration)
        current = recording
    }

    private func start(at date: Date) {
        guard current == nil else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let recording: Recording
        do {
            recording = Recording(try HKWorkoutSession(healthStore: store, configuration: config))
        } catch {
            log.error("no session: \(error.localizedDescription, privacy: .public)")
            _ = recorder.lost(recorded: 0)
            return
        }
        attach(recording)
        let session = recording.session
        session.startActivity(with: date)
        recording.builder.beginCollection(withStart: date) { [weak self] ok, error in
            guard !ok else { return }
            Task { @MainActor in
                guard let self, let current = self.current, current.session === session else { return }
                self.log.error("no collection: \(error?.localizedDescription ?? "-", privacy: .public)")
                self.endedUnlessFailed(current)
            }
        }
    }

    /// Apple's order: stop at the real end, wait for the system to say so, close the builder, save, end the session.
    private func save(_ save: HealthRecorder.Save) async {
        defer { recorder.closed(save) }
        guard let recording = current else { return }
        defer {
            recording.session.end()
            clear()
        }
        if !recording.isStopped {
            recording.session.stopActivity(with: save.end)
            for _ in 0..<Int(Self.patience * 10) where !recording.isStopped { try? await Task.sleep(for: .milliseconds(100)) }
        }
        let builder = recording.builder
        let metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: save.summary.workoutID.uuidString,
            "WorkoutName": save.summary.name, "SetCount": save.summary.setCount, "TotalVolumeLb": save.summary.volume,
        ]
        _ = await Bounded.run(seconds: Self.patience) { done in builder.addMetadata(metadata) { ok, _ in done(ok) } }
        let isClosed = await Bounded.run(seconds: Self.patience) { done in
            builder.endCollection(withEnd: save.end) { ok, _ in done(ok) }
        }
        // No error = saved (the workout itself is nil while the watch is locked).
        let isSaved = isClosed ? await Bounded.run(seconds: Self.patience) { done in
            builder.finishWorkout { _, error in done(error == nil) }
        } : false
        if !isClosed { builder.discardWorkout() }
        log.info("saved=\(isSaved)")
    }

    private func discard() {
        guard let recording = current else { return }
        recording.isEnding = true
        recording.builder.discardWorkout()
        recording.session.end()
        clear()
    }

    private func clear() {
        current = nil
        heartRate = nil
        isRunning = false
    }

    /// He paused the workout (its first part is in Health) and then discarded it. Health may be locked: three tries.
    private func delete(_ id: UUID) async {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id.uuidString])
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(20)) }
            let isDone = await Bounded.run(seconds: Self.patience) { done in
                store.deleteObjects(of: .workoutType(), predicate: predicate) { ok, _, _ in done(ok) }
            }
            if isDone { return }
        }
        log.error("could not delete a discarded workout")
    }

    // MARK: What the system reports

    fileprivate func changed(_ session: HKWorkoutSession, to state: HKWorkoutSessionState) {
        guard let current, current.session === session else { return }
        isRunning = state == .running || state == .paused
        if isRunning { current.wasRunning = true }
        guard state == .stopped || state == .ended else { return }
        current.isStopped = true
        endedUnlessFailed(current)
    }

    /// The reason (`failed`) can come just after the fact, and decides whether a later try makes sense.
    private func endedUnlessFailed(_ recording: Recording) {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if current === recording { ended(recording) }
        }
    }

    fileprivate func failed(_ session: HKWorkoutSession, _ error: Error?) {
        guard let current, current.session === session else { return }
        log.error("session failed: \(error?.localizedDescription ?? "-", privacy: .public)")
        if !current.isEnding, !current.wasRunning, (error as? HKError)?.code == .errorBackgroundWorkoutSessionNotAllowed {
            needsForeground = true
            recorder.forgetRunning()
            discard()
            return
        }
        // Apple's Workout app, or another one, has the watch (or any other error): leave it, no second try.
        ended(current)
    }

    /// The session is over without us asking.
    private func ended(_ recording: Recording) {
        guard !recording.isEnding else { return }
        isRunning = false
        guard recording.wasRunning else {
            // It never ran, so no other app took it over: refused (in the background its reason can come late). Not blocked;
            // tried again at the next wake or when the app is in front.
            log.info("never ran: try again later")
            needsForeground = true
            recorder.forgetRunning()
            discard()
            return
        }
        perform(recorder.lost(recorded: Date().timeIntervalSince(recording.createdAt)))
    }

    private var isAutomated: Bool {
        #if DEBUG
        return WatchDebug.isAutomated
        #else
        return false
        #endif
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.changed(workoutSession, to: toState) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.failed(workoutSession, error) }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let bpm = workoutBuilder.statistics(for: type)?.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        else { return }
        Task { @MainActor in if self.current?.builder === workoutBuilder { self.heartRate = bpm } }
    }
}
