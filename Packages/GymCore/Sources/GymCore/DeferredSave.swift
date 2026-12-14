import Foundation

/// When a session change reaches the disk (pass 10). A set tick saves a moment later instead of in the tap, so the
/// save and the refresh it sets off stay out of the tick's first frames. Rules:
/// - One fixed deadline: the first pending change arms a save `maxDelay` out; later changes never push it back.
/// - Any other save (focus moving on, Finish, leaving the app) saves everything at once and clears the deadline.
/// - A rest-timer change while a save is pending is held and reported (persisted to the App Group, notification,
///   Live Activity) only when that save runs, so the stored timer and the stored tick never disagree.
public struct DeferredSave: Equatable, Sendable {
    public static let maxDelay: TimeInterval = 0.35

    public private(set) var deadline: Date?
    public private(set) var timerHeld = false

    public init() {}

    public var isPending: Bool { deadline != nil }

    /// A change that may wait. Returns the moment to save at when a new save must be armed, nil when one is already
    /// armed (it covers this change too).
    public mutating func requestSave(now: Date) -> Date? {
        guard deadline == nil else { return nil }
        let d = now.addingTimeInterval(Self.maxDelay)
        deadline = d
        return d
    }

    /// The rest timer changed. True: report it now. False: held until the pending save runs (`didSave`).
    public mutating func timerChanged() -> Bool {
        guard isPending else { return true }
        timerHeld = true
        return false
    }

    /// Leaving the foreground (scene phase inactive/background): whether the session must save now. A held rest
    /// timer (and with it the Live Activity / notification update) only goes out with a save.
    public func mustSaveOnLeavingForeground(hasChanges: Bool) -> Bool {
        hasChanges || isPending
    }

    /// A save ran (at the deadline or for any other reason). Returns whether a held timer change must be reported now.
    public mutating func didSave() -> Bool {
        deadline = nil
        let held = timerHeld
        timerHeld = false
        return held
    }
}

/// A rest restored at launch (App Group store) is only kept if it can still be right: it belongs to no set (started
/// from the timer button) or its set is still checked. A rest whose set is unchecked or gone came from a tick that
/// never reached the disk and is dropped (with its notification).
public enum RestRestore {
    /// `ownerCompleted`: nil when the rest names no set; for a named set, whether it exists and is checked.
    public static func keep(_ state: RestTimerState, ownerCompleted: Bool?) -> Bool {
        guard state.setID != nil else { return true }
        return ownerCompleted == true
    }
}
