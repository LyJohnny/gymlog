import Foundation
import SwiftData

public enum GymStore {
    public static let appGroupID = "group.com.johnnyly.gymlog"

    public static let schema = Schema([
        Exercise.self, WorkoutTemplate.self, TemplateExercise.self, TemplateSet.self,
        Workout.self, WorkoutExercise.self, SetEntry.self, BodyMeasurement.self,
    ])

    /// App-group UserDefaults (falls back to standard when the group is unavailable).
    public static var sharedDefaults: UserDefaults { UserDefaults(suiteName: appGroupID) ?? .standard }

    /// The shared container: in the App Group folder when entitled, else the default location. `inMemory` for tests/previews.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            config = ModelConfiguration(schema: schema, url: group.appending(path: "GymLog.store"))
        } else {
            config = ModelConfiguration(schema: schema)
        }
        return try ModelContainer(for: schema, configurations: config)
    }
}

/// User settings in app-group UserDefaults. Keys are public so SwiftUI can use `@AppStorage(key, store: GymStore.sharedDefaults)`.
public struct AppSettings {
    public enum Key {
        public static let defaultRest = "defaultRestSeconds"
        public static let oneTapStart = "oneTapStart"
        public static let alwaysUpdateTemplate = "alwaysUpdateTemplate"
        public static let weeklyGoal = "weeklyGoal"
        public static let sound = "timerSound"
        public static let haptics = "timerHaptics"
    }

    public static let defaultValues: [String: Any] = [
        Key.defaultRest: 120, Key.oneTapStart: true, Key.alwaysUpdateTemplate: true,
        Key.weeklyGoal: 3, Key.sound: true, Key.haptics: true,
    ]

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = GymStore.sharedDefaults) {
        self.defaults = defaults
        defaults.register(defaults: Self.defaultValues)
    }

    /// Rest seconds for new sets with no template/exercise value (default 120).
    public var defaultRest: Int {
        get { defaults.integer(forKey: Key.defaultRest) }
        nonmutating set { defaults.set(newValue, forKey: Key.defaultRest) }
    }
    /// Tapping a template card starts it without the preview sheet (default on).
    public var oneTapStart: Bool {
        get { defaults.bool(forKey: Key.oneTapStart) }
        nonmutating set { defaults.set(newValue, forKey: Key.oneTapStart) }
    }
    /// Finishing a workout updates its template's values without asking (default on).
    public var alwaysUpdateTemplate: Bool {
        get { defaults.bool(forKey: Key.alwaysUpdateTemplate) }
        nonmutating set { defaults.set(newValue, forKey: Key.alwaysUpdateTemplate) }
    }
    /// Gym days per week goal (default 3).
    public var weeklyGoal: Int {
        get { defaults.integer(forKey: Key.weeklyGoal) }
        nonmutating set { defaults.set(newValue, forKey: Key.weeklyGoal) }
    }
    public var sound: Bool {
        get { defaults.bool(forKey: Key.sound) }
        nonmutating set { defaults.set(newValue, forKey: Key.sound) }
    }
    public var haptics: Bool {
        get { defaults.bool(forKey: Key.haptics) }
        nonmutating set { defaults.set(newValue, forKey: Key.haptics) }
    }
}
