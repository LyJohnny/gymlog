import Foundation

/// The end time picked in "Adjust Start/End Time" for the active workout, kept in app-group defaults so a relaunch
/// before Finish does not lose it. One value, tagged with its workout's id (another workout never picks it up).
public struct PlannedEndStore {
    static let key = "plannedEnd"
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = GymStore.sharedDefaults) { self.defaults = defaults }

    /// nil clears it.
    public func save(_ end: Date?, for workoutID: UUID) {
        if let end {
            defaults.set(["workout": workoutID.uuidString, "end": end.timeIntervalSince1970], forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }

    public func load(for workoutID: UUID) -> Date? {
        guard let dict = defaults.dictionary(forKey: Self.key), dict["workout"] as? String == workoutID.uuidString,
              let t = dict["end"] as? Double else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    public func clear() { defaults.removeObject(forKey: Self.key) }
}
