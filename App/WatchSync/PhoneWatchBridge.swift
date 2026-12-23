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
    private var observer: NSObjectProtocol?
    private static let logKey = "watchCommandLog"
    private var commandLog: WatchCommandLog = {
        guard let data = UserDefaults.standard.data(forKey: PhoneWatchBridge.logKey),
              let log = try? JSONDecoder().decode(WatchCommandLog.self, from: data) else { return WatchCommandLog() }
        return log
    }()

    /// Call once at launch.
    func start(session: WorkoutSession) {
        guard self.session == nil, WCSession.isSupported() else { return }
        self.session = session
        observer = NotificationCenter.default.addObserver(forName: .gymlogSessionChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PhoneWatchBridge.shared.push() }
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Snapshot

    func snapshot() -> WatchSnapshot {
        guard let session else { return WatchSnapshot() }
        let context = session.context
        let templates = ((try? context.fetch(FetchDescriptor<WorkoutTemplate>())) ?? [])
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
            .map { t in
                WatchSnapshot.Template(id: t.id, name: t.name,
                                       summary: t.sortedExercises.compactMap { $0.exercise?.name }.joined(separator: ", "),
                                       lastPerformedAt: t.lastPerformedAt)
            }
        let active = session.activeWorkout.map { w in
            WatchSnapshot.ActiveWorkout(id: w.id, name: w.name, startedAt: w.startedAt, exercises: w.sortedEntries.map { e in
                let p = session.placeholders(for: e)
                return WatchSnapshot.Exercise(
                    name: e.exercise?.name ?? "Exercise", weightStep: e.exercise?.effectiveWeightIncrement ?? 5,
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
        return WatchSnapshot(templates: templates, active: active, rest: session.restTimer,
                             processedCommandIDs: commandLog.ids, generatedAt: Date(), paused: paused)
    }

    private func payload() -> [String: Any]? {
        WatchWire.encode(snapshot()).map { [WatchWire.snapshotKey: $0] }
    }

    /// Latest state to the watch: application context (latest wins, delivered whenever) plus a message if it is awake.
    func push() {
        let wc = WCSession.default
        guard wc.activationState == .activated, wc.isPaired, wc.isWatchAppInstalled, let payload = payload() else { return }
        do { try wc.updateApplicationContext(payload) } catch { log.error("context failed: \(error.localizedDescription)") }
        if wc.isReachable { wc.sendMessage(payload, replyHandler: nil) { _ in } }
    }

    // MARK: Commands

    /// Applies a command once (replays, and commands for another workout or rest timer, are ignored) and returns the fresh snapshot payload for the reply.
    func handle(_ command: WatchCommand) -> [String: Any] {
        if let session, commandLog.markProcessed(command.id) {
            saveLog()
            log.info("watch command \(String(describing: command.action), privacy: .public)")
            if WatchCommandLog.isStale(command) {
                log.info("dropped stale command")
            } else if !command.applies(toWorkout: session.activeWorkout?.id, rest: session.restTimer) {
                log.info("dropped command for another workout or rest timer") // e.g. a queued Finish from an earlier workout
            } else {
                // Queued while the phone was away: happened when tapped, not now (set times, rest left, workout end).
                let at = min(command.sentAt, Date())
                switch command.action {
                case let .startTemplate(id): session.start(templateID: id)
                case let .completeSet(_, setID, weight, reps): session.completeSet(id: setID, weight: weight, reps: reps, now: at)
                case .skipRest: session.skipRest(now: at)
                case let .adjustRest(_, _, seconds): session.adjustRest(by: TimeInterval(seconds), now: at)
                case let .finish(_, discard): session.finish(discardUnfinished: discard, present: true, now: at)
                case .requestSnapshot: break
                }
            }
        }
        return payload() ?? [:]
    }

    private func saveLog() {
        UserDefaults.standard.set(try? JSONEncoder().encode(commandLog), forKey: Self.logKey)
    }
}

extension PhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate() // switched to another watch
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.push() }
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
