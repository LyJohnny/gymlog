import Foundation
import GymCore
import UserNotifications

// Watch rest logic with no UI, so it can be tested on the Mac (symlinked into Packages/GymCore/Tests/GymCoreTests).

/// Sizes the countdown so the digits always stay inside the ring.
enum RestDial {
    /// Widths in ems of the system font, bold, monospaced digits (rounded up; checked against the real font in tests).
    static let digitWidth = 0.68, colonWidth = 0.36
    /// The digits sit a little above the centre (label under them): their far corner, in ems from the centre.
    static let cornerHeight = 0.55
    /// Free space between the digits' corners and the ring.
    static let gap = 3.0

    static func textWidth(_ text: String, size: Double) -> Double {
        text.reduce(0) { $0 + ($1 == ":" ? colonWidth : digitWidth) } * size
    }

    /// Largest size whose text box, corners included, fits inside a ring of `diameter` drawn with `lineWidth`.
    static func fontSize(diameter: Double, lineWidth: Double, text: String) -> Double {
        let radius = max(0, diameter / 2 - lineWidth - gap)
        let halfWidth = textWidth(text, size: 1) / 2
        return (radius / (halfWidth * halfWidth + cornerHeight * cornerHeight).squareRoot()).rounded(.down)
    }

    /// Always-On at one update a minute: minutes only, so no second on screen is ever stale.
    static func coarse(_ remaining: TimeInterval) -> String {
        remaining < 60 ? "<1 min" : "\(Int((remaining / 60).rounded(.up))) min"
    }
}

/// The watch's own "Rest complete" notification: when to schedule it, its buttons, and what they do.
enum RestAlert {
    static let identifier = "gymlog.rest"
    /// Another set follows: Done, +15 s, Open. Nothing left to tick: +15 s, Open.
    static let category = "gymlog.rest.next", lastCategory = "gymlog.rest.last"
    static let doneAction = "gymlog.rest.done", extendAction = "gymlog.rest.extend", openAction = "gymlog.rest.open"
    private static let workoutKey = "workout", restSetKey = "restSet", nextSetKey = "nextSet"

    /// One alert per rest end on the wrist. iOS forwards the phone's own "Rest complete" to the watch (phone locked), and
    /// a second one from here would buzz twice. So the watch schedules its own only when the phone cannot do it: the
    /// phone does not have exactly this timer (queued tick, watch-only +15 s), or it is out of reach.
    static func watchSchedules(shown: RestTimerState?, phone: RestTimerState?, phoneInRange: Bool, now: Date = Date()) -> Bool {
        guard let shown, !shown.isPaused, !shown.isFinished(at: now) else { return false }
        return !(phoneInRange && phone == shown)
    }

    /// `WCSession.isReachable` also turns false when this app merely leaves the screen, which says nothing about the
    /// phone (taking it at its word scheduled a second alert each time). "Not reachable" counts only while the app could
    /// reach a phone (`canReach`: in front, or in a workout session); otherwise what we knew before still stands.
    static func phoneInRange(before: Bool, isReachable: Bool, canReach: Bool) -> Bool {
        isReachable || (before && !canReach)
    }

    static var categories: Set<UNNotificationCategory> {
        let done = UNNotificationAction(identifier: doneAction, title: "Done")
        let extend = UNNotificationAction(identifier: extendAction, title: "+15 s")
        let open = UNNotificationAction(identifier: openAction, title: "Open", options: .foreground)
        return [UNNotificationCategory(identifier: category, actions: [done, extend, open], intentIdentifiers: []),
                UNNotificationCategory(identifier: lastCategory, actions: [extend, open], intentIdentifiers: [])]
    }

    static func content(for rest: RestTimerState, in snapshot: WatchSnapshot) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = RestNotice.title
        // The numbers first: the banner over another app shows only the start of the text.
        if let next = snapshot.nextSet {
            content.body = "\(next.set.target), set \(next.position.number) of \(next.position.count)\n\(next.exercise.name)"
        } else {
            content.body = "Last set done"
        }
        content.sound = .default
        // Only breaks through Focus once the watch target has the time-sensitive entitlement; a normal alert until then.
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = snapshot.nextSet == nil ? lastCategory : category
        var info: [String: String] = [:]
        info[workoutKey] = snapshot.active?.id.uuidString
        info[restSetKey] = rest.setID?.uuidString
        info[nextSetKey] = snapshot.nextSet?.set.id.uuidString
        content.userInfo = info
        return content
    }

    enum Response: Equatable {
        case complete(workoutID: UUID, setID: UUID)
        case extend
        case nothing
    }

    /// What a tapped button does now. The ids travel with the notification, so an old one never acts on another
    /// workout, a set that is already ticked, or a newer rest.
    static func response(to action: String, userInfo: [AnyHashable: Any], snapshot: WatchSnapshot, now: Date = Date()) -> Response {
        func id(_ key: String) -> UUID? { (userInfo[key] as? String).flatMap(UUID.init(uuidString:)) }
        guard let workoutID = id(workoutKey), let active = snapshot.active, active.id == workoutID else { return .nothing }
        switch action {
        case doneAction:
            guard let setID = id(nextSetKey),
                  active.exercises.contains(where: { $0.sets.contains { $0.id == setID && !$0.isDone } }) else { return .nothing }
            return .complete(workoutID: workoutID, setID: setID)
        case extendAction:
            if let rest = snapshot.rest, !rest.isFinished(at: now) { return .nothing }
            // The next set was ticked in the meantime: that rest is history.
            if let setID = id(nextSetKey), snapshot.nextSet?.set.id != setID { return .nothing }
            return .extend
        default:
            return .nothing
        }
    }
}

extension WatchSnapshot.SetItem {
    /// "90 lb × 8".
    var target: String { Fmt.set(weight: shownWeight, reps: shownReps).replacingOccurrences(of: " x ", with: " × ") }
}

extension WatchSnapshot {
    /// The set to do next with its exercise and place ("Set 3 of 4").
    var nextSet: (exercise: Exercise, set: SetItem, position: Position)? {
        guard let active, let position else { return nil }
        let exercise = active.exercises[position.exerciseIndex]
        return (exercise, exercise.sets[position.setIndex], position)
    }

    /// The phone's state with the watch's unconfirmed commands on top, each at the time it was tapped. (Replaying them
    /// at "now" restarted the rest on every refresh while the phone was away.) A rest that is over is dropped;
    /// `extra` is a watch-only +15 s taken after the end.
    func shown(pending: [WatchCommand], extra: RestTimerState?, now: Date = Date()) -> WatchSnapshot {
        let processed = Set(processedCommandIDs)
        var s = pending.filter { !processed.contains($0.id) }.reduce(self) { before, command in
            var after = before.applying(command, now: command.sentAt)
            // The phone already runs a newer rest: a tick made before it logs its set only (same rule as the phone).
            if case .completeSet = command.action, let rest = before.rest, !rest.isPaused,
               rest.startedAt > command.sentAt.addingTimeInterval(0.01) { after.rest = rest }
            return after
        }
        if let rest = s.rest, rest.isFinished(at: now) { s.rest = nil }
        if s.rest == nil, s.active != nil, let extra, !extra.isFinished(at: now) { s.rest = extra }
        return s
    }
}
