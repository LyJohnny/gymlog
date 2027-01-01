import Foundation
import GymCore
import Observation
import os
import UserNotifications
import WatchConnectivity
import WatchKit

/// Watch state: the last phone snapshot with not-yet-confirmed commands replayed on top (optimistic UI), the command
/// queue, and the rest-end moment, haptic and notification. Works from the last snapshot when the phone is unreachable.
@MainActor @Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    /// What the screens show.
    private(set) var snapshot: WatchSnapshot
    private(set) var isReachable = false
    /// A start was sent and we are waiting for the phone's workout.
    private(set) var startingTemplateID: UUID?
    /// The last rest has run out and its next set is not ticked yet ("Rest over" on the set screen).
    private(set) var restOver = false
    /// The short full-screen "Rest over" moment, only when the rest ends with the app in front.
    private(set) var showsRestOver = false

    @ObservationIgnored private var phoneSnapshot: WatchSnapshot
    @ObservationIgnored private var pending: [WatchCommand]
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var restOverTask: Task<Void, Never>?
    /// +15 s taken after the rest was over: the phone no longer has that timer, so it lives only here.
    @ObservationIgnored private var extraRest: RestTimerState?
    /// The last rest that ran out (kept so "+15 s" on its notification has something to extend).
    @ObservationIgnored private var endedRest: RestTimerState?
    /// See `RestAlert.phoneInRange`. Unknown counts as away (a missed alert is worse than a double one); kept across
    /// launches because a background launch (a notification button) cannot tell.
    @ObservationIgnored private var phoneInRange = UserDefaults.standard.bool(forKey: "watchPhoneInRange") {
        didSet { UserDefaults.standard.set(phoneInRange, forKey: "watchPhoneInRange") }
    }
    @ObservationIgnored private var demo = false

    private static let snapshotKey = "watchSnapshot", pendingKey = "watchPending"
    @ObservationIgnored private let log = Logger(subsystem: "com.johnnyly.gymlog.watchkitapp", category: "sync")

    override init() {
        let d = UserDefaults.standard
        phoneSnapshot = d.data(forKey: Self.snapshotKey).flatMap { try? JSONDecoder().decode(WatchSnapshot.self, from: $0) } ?? WatchSnapshot()
        pending = d.data(forKey: Self.pendingKey).flatMap { try? JSONDecoder().decode([WatchCommand].self, from: $0) } ?? []
        snapshot = phoneSnapshot.shown(pending: pending, extra: nil)
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().setNotificationCategories(RestAlert.categories)
        if snapshot.rest != nil { restChanged() } // relaunched mid-rest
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
        restChanged()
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
            switch action {
            case .completeSet, .finish:
                extraRest = nil
                restOver = false
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [RestAlert.identifier])
            case .skipRest: extraRest = nil
            default: break
            }
            refresh(byUser: true)
        }
        transmit(command)
    }

    /// Everything the phone has not confirmed, in order (sent before the link was up, or lost). Repeats are harmless:
    /// the phone ignores ids it has processed.
    private func resendPending() { pending.forEach(transmit) }

    private func transmit(_ command: WatchCommand) {
        let isRequest = command.action == .requestSnapshot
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

    // MARK: Rest buttons

    func skipRest() {
        guard let workoutID = snapshot.active?.id, let rest = snapshot.rest else { return }
        send(.skipRest(workoutID: workoutID, setID: rest.setID))
    }

    func addRest(seconds: Int = 15) {
        guard let workoutID = snapshot.active?.id, let rest = snapshot.rest else { return }
        if let extra = extraRest, extra == rest { // the phone does not know this one
            extraRest = extra.adjusted(by: TimeInterval(seconds))
            refresh(byUser: true)
        } else {
            send(.adjustRest(workoutID: workoutID, setID: rest.setID, seconds: seconds))
        }
    }

    /// A button on the "Rest complete" notification.
    private func respond(to action: String, userInfo: [AnyHashable: Any]) async {
        switch RestAlert.response(to: action, userInfo: userInfo, snapshot: snapshot) {
        case let .complete(workoutID, setID):
            WKInterfaceDevice.current().play(.click)
            send(.completeSet(workoutID: workoutID, setID: setID, weight: nil, reps: nil))
            // Launched in the background just for this: stay awake until the phone has confirmed (or a few seconds), so
            // the tick is sent and the watch's own alert for the new rest is dropped again.
            for _ in 0..<20 where !pending.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        case .extend:
            var rest = endedRest ?? .start(seconds: 0, setID: nil, exerciseName: "", nextSetText: "")
            if let next = snapshot.nextSet {
                rest.exerciseName = next.exercise.name
                rest.nextSetText = WorkoutLogic.nextSetText(weight: next.set.shownWeight, reps: next.set.shownReps,
                                                            number: next.position.number, count: next.position.count)
            } else {
                rest.nextSetText = "Last set done"
            }
            rest.total = 15
            extraRest = rest.reset()
            refresh(byUser: true)
        case .nothing:
            break
        }
    }

    // MARK: Snapshots

    private func receive(_ snap: WatchSnapshot) {
        guard snap.generatedAt >= phoneSnapshot.generatedAt else { return } // an older message arriving late
        phoneSnapshot = snap
        // The phone's kg/lb choice, so `WeightUnit.current` (set texts, the crown) follows it here too.
        GymStore.sharedDefaults.set((snap.weightUnit ?? .lb).rawValue, forKey: AppSettings.Key.weightUnit)
        log.info("snapshot: \(snap.templates.count) templates, active=\(snap.active?.name ?? "none", privacy: .public)")
        let processed = Set(snap.processedCommandIDs)
        pending.removeAll { processed.contains($0.id) }
        if snap.active != nil || pending.allSatisfy({ if case .startTemplate = $0.action { false } else { true } }) {
            startingTemplateID = nil
        }
        refresh()
    }

    /// `byUser`: a tap here changed the state, so a rest that disappears was skipped, not finished.
    private func refresh(byUser: Bool = false) {
        let old = snapshot.rest
        snapshot = phoneSnapshot.shown(pending: pending, extra: extraRest)
        let d = UserDefaults.standard
        d.set(WatchWire.encode(phoneSnapshot), forKey: Self.snapshotKey)
        d.set(WatchWire.encode(pending), forKey: Self.pendingKey)
        if snapshot.active == nil { restOver = false; extraRest = nil }
        guard snapshot.rest != old else {
            scheduleAlert() // same rest, but the phone may have just confirmed it: then the alert is the phone's
            return
        }
        restChanged()
        // The phone clears its timer at the very end too, and that can reach us just before our own timer fires.
        if !byUser, snapshot.rest == nil, snapshot.active != nil, let old, !old.isPaused, old.remaining() < 1 { restEnded(old) }
    }

    // MARK: Rest end

    private func restChanged() {
        restTask?.cancel()
        scheduleAlert()
        guard let rest = snapshot.rest else { return }
        restOver = false
        showsRestOver = false
        guard !rest.isPaused else { return }
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(rest.remaining()))
            guard !Task.isCancelled, let self, self.snapshot.rest == rest else { return }
            self.snapshot.rest = nil
            self.restEnded(rest)
        }
    }

    /// In front again: the link's state can be trusted now (it may have changed, or been unknown, in the background).
    func becameActive() {
        guard !demo else { return }
        setReachable(WCSession.default.isReachable)
    }

    private func setReachable(_ reachable: Bool) {
        isReachable = reachable
        let canReach = WKApplication.shared().applicationState == .active || WorkoutManager.shared.isRunning
        phoneInRange = RestAlert.phoneInRange(before: phoneInRange, isReachable: reachable, canReach: canReach)
        scheduleAlert() // the phone's alert only reaches the wrist while it is in range
    }

    /// Schedules or removes the watch's own notification (`RestAlert.watchSchedules`: one alert per rest end).
    private func scheduleAlert() {
        guard !demo else { return }
        let center = UNUserNotificationCenter.current()
        guard let rest = snapshot.rest, RestAlert.watchSchedules(shown: rest, phone: phoneSnapshot.rest, phoneInRange: phoneInRange) else {
            center.removePendingNotificationRequests(withIdentifiers: [RestAlert.identifier])
            return
        }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, rest.remaining()), repeats: false)
        center.add(UNNotificationRequest(identifier: RestAlert.identifier, content: RestAlert.content(for: rest, in: snapshot),
                                         trigger: trigger))
    }

    /// With the app in front (also wrist down in a workout: inactive, not background) the app itself taps him and shows
    /// the moment; `willPresent` keeps notifications quiet then. In the background the notification does it.
    private func restEnded(_ rest: RestTimerState) {
        endedRest = rest
        extraRest = nil
        restOver = true
        let isLate = -rest.endsAt.timeIntervalSinceNow > 2 // the app was asleep; the notification already told him
        guard !isLate, WKApplication.shared().applicationState != .background else { return }
        WKInterfaceDevice.current().play(.notification)
        showsRestOver = true
        restOverTask?.cancel()
        restOverTask = Task { [weak self] in
            #if DEBUG
            if WatchDebug.holdsRestOver { return }
            #endif
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.showsRestOver = false
        }
    }

    func dismissRestOver() { showsRestOver = false }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        let reachable = session.isReachable
        Task { @MainActor in
            self.log.info("activated state=\(state.rawValue) reachable=\(reachable) error=\(error?.localizedDescription ?? "-", privacy: .public)")
            self.setReachable(reachable)
            if let snap = WatchWire.decode(WatchSnapshot.self, from: context, key: WatchWire.snapshotKey) { self.receive(snap) }
            guard !self.demo, state == .activated else { return }
            self.resendPending()
            if reachable { self.send(.requestSnapshot) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            guard !self.demo else { return }
            self.setReachable(reachable)
            if reachable {
                self.resendPending()
                self.send(.requestSnapshot)
            }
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
    /// In front, the app plays its own haptic and "Rest over"; do not show a second alert.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        []
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await respond(to: response.actionIdentifier, userInfo: response.notification.request.content.userInfo)
    }
}
