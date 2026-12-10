import Foundation
import GymCore
import Observation
import os
import UserNotifications
import WatchConnectivity
import WatchKit

/// Watch state: the last phone snapshot with not-yet-confirmed commands replayed on top (optimistic UI), the command
/// queue, and the rest-end haptic/notification. Works from the last snapshot when the phone is unreachable.
@MainActor @Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    /// What the screens show.
    private(set) var snapshot: WatchSnapshot
    private(set) var isReachable = false
    /// A start was sent and we are waiting for the phone's workout.
    private(set) var startingTemplateID: UUID?

    @ObservationIgnored private var phoneSnapshot: WatchSnapshot
    @ObservationIgnored private var pending: [WatchCommand]
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var demo = false

    private static let snapshotKey = "watchSnapshot", pendingKey = "watchPending"
    private static let restNotificationID = "gymlog.rest"
    @ObservationIgnored private let log = Logger(subsystem: "com.johnnyly.gymlog.watchkitapp", category: "sync")

    override init() {
        let d = UserDefaults.standard
        phoneSnapshot = d.data(forKey: Self.snapshotKey).flatMap { try? JSONDecoder().decode(WatchSnapshot.self, from: $0) } ?? WatchSnapshot()
        pending = d.data(forKey: Self.pendingKey).flatMap { try? JSONDecoder().decode([WatchCommand].self, from: $0) } ?? []
        snapshot = phoneSnapshot.reconciled(with: pending)
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        UNUserNotificationCenter.current().delegate = self
        #if DEBUG
        if WatchDebug.isAutomated { return }
        #endif
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    #if DEBUG
    /// Canned state for screenshots; no phone traffic.
    func loadDemo(_ snapshot: WatchSnapshot) {
        demo = true
        phoneSnapshot = snapshot
        pending = []
        self.snapshot = snapshot
        isReachable = !UserDefaults.standard.bool(forKey: "gymlogWatchOffline")
    }
    #endif

    // MARK: Commands

    func send(_ action: WatchCommand.Action) {
        let command = WatchCommand(action)
        log.info("send \(String(describing: action), privacy: .public) reachable=\(WCSession.default.isReachable)")
        let isRequest = action == .requestSnapshot
        if case let .startTemplate(id) = action { startingTemplateID = id }
        if !isRequest {
            pending.append(command)
            refresh()
        }
        guard !demo, WCSession.default.activationState == .activated, let data = WatchWire.encode(command) else { return }
        let message = [WatchWire.commandKey: data]
        if isRequest {
            guard WCSession.default.isReachable else { return }
            WCSession.default.sendMessage(message, replyHandler: { reply in
                guard let snap = WatchWire.decode(WatchSnapshot.self, from: reply, key: WatchWire.snapshotKey) else { return }
                Task { @MainActor in self.receive(snap) }
            }, errorHandler: nil)
            return
        }
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: { reply in
                guard let snap = WatchWire.decode(WatchSnapshot.self, from: reply, key: WatchWire.snapshotKey) else { return }
                Task { @MainActor in self.receive(snap) }
            }, errorHandler: { _ in
                // The phone may or may not have it; queueing again is safe because the phone ignores repeated ids.
                WCSession.default.transferUserInfo(message)
            })
        } else {
            WCSession.default.transferUserInfo(message)
        }
    }

    // MARK: Snapshots

    private func receive(_ snap: WatchSnapshot) {
        guard snap.generatedAt >= phoneSnapshot.generatedAt else { return } // an older message arriving late
        phoneSnapshot = snap
        log.info("snapshot: \(snap.templates.count) templates, active=\(snap.active?.name ?? "none", privacy: .public)")
        let processed = Set(snap.processedCommandIDs)
        pending.removeAll { processed.contains($0.id) }
        if snap.active != nil || pending.allSatisfy({ if case .startTemplate = $0.action { false } else { true } }) {
            startingTemplateID = nil
        }
        refresh()
    }

    private func refresh() {
        let old = snapshot.rest
        snapshot = phoneSnapshot.reconciled(with: pending)
        let d = UserDefaults.standard
        d.set(WatchWire.encode(phoneSnapshot), forKey: Self.snapshotKey)
        d.set(WatchWire.encode(pending), forKey: Self.pendingKey)
        if snapshot.rest != old { restChanged() }
    }

    // MARK: Rest end

    /// The running rest, or nil once it has run out (the phone clears it a moment later).
    func activeRest(at date: Date = Date()) -> RestTimerState? {
        guard let rest = snapshot.rest, !rest.isFinished(at: date) else { return nil }
        return rest
    }

    private func restChanged() {
        restTask?.cancel()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
        guard let rest = snapshot.rest, !rest.isPaused, rest.remaining() > 0 else { return }
        // Wrist down / app not frontmost: the notification taps him.
        if !demo {
            let content = UNMutableNotificationContent()
            content.title = "Rest complete"
            content.body = rest.nextSetText.isEmpty ? "" : "Next: \(rest.nextSetText)"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, rest.remaining()), repeats: false)
            center.add(UNNotificationRequest(identifier: Self.restNotificationID, content: content, trigger: trigger))
        }
        // App in front: haptic and back to the set screen.
        let watched = rest
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(watched.remaining()))
            guard !Task.isCancelled, let self, self.snapshot.rest == watched else { return }
            if WKApplication.shared().applicationState == .active {
                center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationID])
                WKInterfaceDevice.current().play(.notification)
            }
            self.phoneSnapshot.rest = nil
            self.refresh()
        }
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        let reachable = session.isReachable
        Task { @MainActor in
            self.log.info("activated state=\(state.rawValue) reachable=\(reachable) error=\(error?.localizedDescription ?? "-", privacy: .public)")
            self.isReachable = reachable
            if let snap = WatchWire.decode(WatchSnapshot.self, from: context, key: WatchWire.snapshotKey) { self.receive(snap) }
            if !self.demo, state == .activated, reachable { self.send(.requestSnapshot) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            guard !self.demo else { return }
            self.isReachable = reachable
            if reachable { self.send(.requestSnapshot) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let snap = WatchWire.decode(WatchSnapshot.self, from: context, key: WatchWire.snapshotKey) else { return }
        Task { @MainActor in if !self.demo { self.receive(snap) } }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let snap = WatchWire.decode(WatchSnapshot.self, from: message, key: WatchWire.snapshotKey) else { return }
        Task { @MainActor in if !self.demo { self.receive(snap) } }
    }
}

extension WatchStore: UNUserNotificationCenterDelegate {
    /// In front, the in-app haptic already played; do not show a second alert.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        []
    }
}
