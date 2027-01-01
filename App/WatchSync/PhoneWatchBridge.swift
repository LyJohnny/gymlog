import Foundation
import GymCore
import os
import SwiftData
import WatchConnectivity

/// Phone side of the watch link. The phone is the source of truth: it pushes a `WatchSnapshot` after every session
/// change and applies the watch's `WatchCommand`s through `WorkoutSession`, ignoring ids it has already processed.
@MainActor
final class PhoneWatchBridge: NSObject {
    static let shared = PhoneWatchBridge()

    private let log = Logger(subsystem: "com.johnnyly.gymlog", category: "watch")
    private var session: WorkoutSession?
    /// Whether a paired watch has GymLog, as the link last reported it; nil until it is up. Kept here because asking the
    /// link can block, and session changes run on the main thread before a tick is saved.
    private(set) var hasWatchApp: Bool?
    /// Sending, in order and never on the main thread.
    private let sendQueue = DispatchQueue(label: "com.johnnyly.gymlog.watch-send", qos: .userInitiated)
    private var observer: NSObjectProtocol?
    private var edits = WatchReplay.EditClock()
    /// Commands that came while there was no session (`storeWillBeReplaced`).
    private var held: [WatchCommand] = []
    private static let logKey = "watchCommandLog"
    private var commandLog: WatchCommandLog = {
        guard let data = UserDefaults.standard.data(forKey: PhoneWatchBridge.logKey),
              let log = try? JSONDecoder().decode(WatchCommandLog.self, from: data) else { return WatchCommandLog() }
        return log
    }()
    /// How recent workouts ended, for the watch's Health workout. On disk: the app may be closed before the watch is back.
    private static let endedKey = "watchEndedWorkouts"
    private var ended: EndedWorkouts = {
        UserDefaults.standard.data(forKey: PhoneWatchBridge.endedKey)
            .flatMap { try? JSONDecoder().decode(EndedWorkouts.self, from: $0) } ?? EndedWorkouts()
    }()

    /// Call once per opened store, before any screen: at launch (iOS also starts the app in the background, for a
    /// notification button, a lock-screen button or a queued watch command), and again with the new session after a
    /// restored backup reopened the store. What was known about edits belongs to the old store and is dropped.
    func start(session: WorkoutSession) {
        guard WCSession.isSupported() else { return }
        self.session = session
        edits = WatchReplay.EditClock()
        edits.note(session.activeWorkout)
        guard observer == nil else {
            let waiting = held
            held = []
            for command in waiting { _ = handle(command) }
            push()
            return
        }
        observer = NotificationCenter.default.addObserver(forName: .gymlogSessionChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let session = self.session else { return } // the current one, never the one at launch
                self.edits.note(session.activeWorkout)
                self.push()
                self.wakeWatchIfNeeded()
            }
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// A restore is about to replace everything: lets go of the session and holds watch commands until `start`. They
    /// are not marked processed, so the watch sends them again if the app is killed in between.
    func storeWillBeReplaced() {
        session = nil
        ended.forgetOpen()
        saveEnded()
    }

    // MARK: Snapshot

    func snapshot() -> WatchSnapshot {
        guard let session else { return WatchSnapshot() }
        let context = session.context
        let templates = TemplateOrder.asOnStart(in: context) // the phone's Start tab, top to bottom
            .map { t in
                WatchSnapshot.Template(id: t.id, name: t.name,
                                       summary: t.sortedExercises.compactMap { $0.exercise?.name }.joined(separator: ", "),
                                       lastPerformedAt: t.lastPerformedAt)
            }
        let active = session.activeWorkout.map { w in
            WatchSnapshot.ActiveWorkout(id: w.id, name: w.name, startedAt: w.startedAt, exercises: w.sortedEntries.map { e in
                let p = session.placeholders(for: e)
                return WatchSnapshot.Exercise(
                    name: e.exercise?.name ?? "Exercise", weightStep: WeightUnit.current.step(for: e.exercise),
                    sets: e.sortedSets.enumerated().map { i, s in
                        WatchSnapshot.SetItem(id: s.id, order: s.order, type: s.type, weight: s.weight, reps: s.reps,
                                              placeholderWeight: i < p.count ? p[i].weight : nil,
                                              placeholderReps: i < p.count ? p[i].reps : nil,
                                              isDone: s.isCompleted, restSeconds: s.restSeconds)
                    })
            }, stretchStart: w.resumedAt ?? w.startedAt, lastPausedAt: WorkoutPause.lastPauseStart(w))
        }
        // The watch ends a paused workout's Health session at its pause (HealthSessionPlan).
        let paused = WorkoutPause.pausedWorkouts(in: context).compactMap { w in
            w.pausedAt.map { WatchSnapshot.PausedWorkout(id: w.id, pausedAt: $0) }
        }
        noteEnded(open: (active.map { [$0.id] } ?? []) + paused.map(\.id), in: context)
        return WatchSnapshot(templates: templates, active: active, rest: session.restTimer,
                             processedCommandIDs: commandLog.ids, generatedAt: Date(), paused: paused, ended: ended.ended,
                             weightUnit: .current)
    }

    private func noteEnded(open: [UUID], in context: ModelContext) {
        let before = ended
        ended.note(open: open) { id in
            let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
            guard let found = try? context.fetch(d) else { return .unknown }
            guard let workout = found.first else { return .gone }
            return workout.endedAt == nil ? .unknown : .ended(.init(workout))
        }
        if ended != before { saveEnded() }
    }

    private func saveEnded() { UserDefaults.standard.set(try? JSONEncoder().encode(ended), forKey: Self.endedKey) }

    func wakeWatchIfNeeded() {
        if let workout = session?.activeWorkout { WatchWorkoutLauncher.shared.workoutChanged(workout) }
    }

    private func payload() -> [String: Any]? {
        guard session != nil else { return nil } // nothing to say, rather than "no templates, no workout"
        return WatchWire.encode(snapshot()).map { [WatchWire.snapshotKey: $0] }
    }

    /// Latest state to the watch: application context (latest wins, delivered whenever) plus a message if it is awake.
    func push() {
        guard hasWatchApp == true, let payload = payload() else { return }
        sendQueue.async { [log] in
            let wc = WCSession.default
            guard wc.activationState == .activated else { return }
            do { try wc.updateApplicationContext(payload) } catch { log.error("context failed: \(error.localizedDescription)") }
            if wc.isReachable { wc.sendMessage(payload, replyHandler: nil) { _ in } }
        }
    }

    /// From the link's own callbacks, which are not on the main thread.
    nonisolated private func noteLink(_ session: WCSession, then: @escaping @MainActor () -> Void = {}) {
        let hasApp = session.activationState == .activated ? session.isPaired && session.isWatchAppInstalled : nil
        Task { @MainActor in
            if hasApp == true, self.hasWatchApp != true { WatchWorkoutLauncher.shared.reconsider() }
            self.hasWatchApp = hasApp
            then()
        }
    }

    // MARK: Commands

    /// Applies a command once (replays, and commands for another workout or rest timer, are ignored) and returns the fresh snapshot payload for the reply.
    func handle(_ command: WatchCommand) -> [String: Any] {
        guard let session else {
            held.append(command)
            return [:]
        }
        if commandLog.markProcessed(command.id) {
            saveLog()
            log.info("watch command \(String(describing: command.action), privacy: .public)")
            if WatchCommandLog.isStale(command) {
                log.info("dropped stale command")
            } else {
                edits.note(session.activeWorkout) // an edit made just before this command, not reported yet
                apply(command, to: session)
                edits.absorb(session.activeWorkout)
            }
        }
        return payload() ?? [:]
    }

    /// Queued while the phone was away: it happened when tapped, not now, and gives way to anything newer on the phone
    /// (`WatchReplay`).
    private func apply(_ command: WatchCommand, to session: WorkoutSession) {
        let now = Date()
        let at = min(command.sentAt, now), rest = session.restTimer
        if case let .completeSet(workoutID, setID, weight, reps) = command.action {
            // Also into a workout paused since: the set was done.
            guard let set = WatchReplay.set(setID, workoutID: workoutID, in: session.context) else { return }
            complete(set, weight: weight, reps: reps, at: at, now: now, in: session)
            return
        }
        guard command.applies(toWorkout: session.activeWorkout?.id, rest: rest) else {
            log.info("dropped command for another workout or rest timer") // e.g. a queued Finish from an earlier workout
            return
        }
        switch command.action {
        case let .startTemplate(id):
            session.start(templateID: id)
        case .skipRest, .adjustRest:
            guard let workout = session.activeWorkout, WatchReplay.adjustsRest(in: workout, at: at, rest: rest, now: now) else { return }
            if case let .adjustRest(_, _, seconds) = command.action {
                session.adjustRest(by: TimeInterval(seconds), now: at)
            } else {
                session.skipRest(now: at)
            }
        case let .finish(_, discard):
            guard let workout = session.activeWorkout,
                  WatchReplay.finishes(workout, at: at, rest: rest, lastEdit: edits.lastEdit, now: now) else {
                log.info("dropped a late Finish: old, or the workout went on")
                return
            }
            session.finish(discardUnfinished: discard, present: true, now: at)
        case .completeSet, .requestSnapshot:
            break
        }
    }

    private func complete(_ set: SetEntry, weight: Double?, reps: Int?, at: Date, now: Date, in session: WorkoutSession) {
        let role = WatchReplay.tick(set, at: at, rest: session.restTimer, now: now)
        if role == .drivesRest || role == .restAlreadyOver, session.restTimer == nil, let workout = set.workoutExercise?.workout {
            WatchReplay.shortenRest(before: at, in: workout)
        }
        switch role {
        case .nothing:
            return
        case .drivesRest:
            session.completeSet(id: set.id, weight: weight, reps: reps, now: at)
            return
        case .restAlreadyOver:
            if session.restTimer != nil { session.skipRest(now: at) } // the older rest and its alert end with this tick
            set.restTakenSeconds = set.restSeconds
        case .logOnly:
            break
        }
        WatchReplay.log(set, weight: weight, reps: reps, placeholder: session.placeholder(for: set), at: at)
        session.context.saveOrReport()
    }

    private func saveLog() {
        UserDefaults.standard.set(try? JSONEncoder().encode(commandLog), forKey: Self.logKey)
    }
}

extension PhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        noteLink(session) {
            self.push()
            self.wakeWatchIfNeeded() // a workout started before the link was up (shortcut on a cold start)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) { noteLink(session) }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate() // switched to another watch
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        noteLink(session) { self.push() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        noteLink(session) { self.push() }
    }

    /// Immediate path (watch awake and reachable): apply, reply with the fresh snapshot.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let command = WatchWire.decode(WatchCommand.self, from: message, key: WatchWire.commandKey)
        Task { @MainActor in
            replyHandler(command.map { self.handle($0) } ?? (self.payload() ?? [:]))
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = WatchWire.decode(WatchCommand.self, from: message, key: WatchWire.commandKey) else { return }
        Task { @MainActor in _ = self.handle(command); self.push() }
    }

    /// Queued path (sent while the phone was unreachable): apply in order, then push the result.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let command = WatchWire.decode(WatchCommand.self, from: userInfo, key: WatchWire.commandKey) else { return }
        Task { @MainActor in _ = self.handle(command); self.push() }
    }
}
