import UserNotifications

/// What the app does about notification permission for rest alerts.
public struct RestAlertStatus: Equatable {
    public let authorization: UNAuthorizationStatus

    public init(_ authorization: UNAuthorizationStatus) { self.authorization = authorization }

    /// "Rest alerts are off" chip in the timer panel (opens Settings): only after a "Don't Allow".
    public var showsOffChip: Bool { authorization == .denied }
    /// Ask now (at workout start, not mid-set): only while never asked.
    public var shouldAsk: Bool { authorization == .notDetermined }
}
