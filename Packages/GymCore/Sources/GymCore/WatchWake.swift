import Foundation

/// Runs a completion-handler call that may never call back: returns false after `seconds`, and nothing is left waiting.
public enum Bounded {
    public static func run(seconds: TimeInterval, _ body: (@escaping @Sendable (Bool) -> Void) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { once.finish(false) }
            body { once.finish($0) }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Bool, Never>?
        init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }

        func finish(_ value: Bool) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: value)
        }
    }
}

/// When the phone may wake the watch app: once when a workout starts or is resumed (each active stretch is its own Health
/// workout), once more at the first set ticked after that if the first try did not work, then never again for that stretch.
/// Kept on disk, so a relaunch does not start over.
public struct WatchWakePolicy: Codable, Equatable, Sendable {
    public static let maxTries = 2
    /// Only right after a start or a tick: an old open workout does not wake the watch because the app was opened.
    public static let freshFor: TimeInterval = 600

    /// One active stretch. Moving the start time ("Adjust Start/End Time") does not make it another one.
    public struct Stretch: Codable, Equatable, Sendable {
        public var workoutID: UUID
        /// nil: the first stretch, never paused.
        public var resumedAt: Date?

        public init(workoutID: UUID, resumedAt: Date? = nil) {
            self.workoutID = workoutID
            self.resumedAt = resumedAt
        }

        /// nil for a paused or finished workout: it never wakes the watch.
        public init?(_ workout: Workout) {
            guard workout.isActive else { return nil }
            self.init(workoutID: workout.id, resumedAt: workout.resumedAt)
        }
    }

    struct Entry: Codable, Equatable, Sendable {
        var stretch: Stretch
        var tries = 0
        var lastTry: Date?
        var worked = false
    }
    private var entries: [Entry] = []

    public init() {}

    public func tries(for stretch: Stretch) -> Int { entries.first { $0.stretch == stretch }?.tries ?? 0 }

    public func isSettled(_ stretch: Stretch) -> Bool {
        entries.first { $0.stretch == stretch }.map { $0.worked || $0.tries >= Self.maxTries } ?? false
    }

    /// True at most twice per stretch; counts the try. `startedAt`: when the stretch began.
    public mutating func shouldTry(_ stretch: Stretch, startedAt: Date, lastTick: Date?, now: Date = Date()) -> Bool {
        guard !isSettled(stretch) else { return false }
        var entry = entries.first { $0.stretch == stretch } ?? Entry(stretch: stretch)
        func fresh(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) < Self.freshFor } ?? false }
        if let lastTry = entry.lastTry {
            guard let lastTick, lastTick > lastTry, fresh(lastTick) else { return false }
        } else {
            guard fresh(startedAt) || fresh(lastTick) else { return false }
        }
        entry.tries += 1
        entry.lastTry = now
        entries = Array((entries.filter { $0.stretch != stretch } + [entry]).suffix(20))
        return true
    }

    public mutating func worked(_ stretch: Stretch) {
        guard let i = entries.firstIndex(where: { $0.stretch == stretch }) else { return }
        entries[i].worked = true
    }
}

/// Asks the watch app to start, by `WatchWakePolicy`. `note` returns at once whatever the launch does.
@MainActor
public final class WatchWaker {
    public typealias Launch = @MainActor (@escaping @Sendable (Bool) -> Void) -> Void

    public private(set) var policy: WatchWakePolicy
    private let defaults: UserDefaults
    private let timeout: TimeInterval
    private let isAllowed: @MainActor () -> Bool
    private let launch: Launch
    private static let key = "watchWakePolicy"

    /// `isAllowed`: the switch is on, Health is available and allowed, a watch with the app is there.
    public init(defaults: UserDefaults, timeout: TimeInterval = 20, isAllowed: @escaping @MainActor () -> Bool, launch: @escaping Launch) {
        self.defaults = defaults
        self.timeout = timeout
        self.isAllowed = isAllowed
        self.launch = launch
        policy = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WatchWakePolicy.self, from: $0) } ?? WatchWakePolicy()
    }

    /// Call on every change of the active workout. True when the watch was asked.
    @discardableResult
    public func note(_ stretch: WatchWakePolicy.Stretch, startedAt: Date, lastTick: Date?, now: Date = Date()) -> Bool {
        guard !policy.isSettled(stretch), isAllowed(), policy.shouldTry(stretch, startedAt: startedAt, lastTick: lastTick, now: now) else { return false }
        save()
        Task { [timeout, launch] in
            guard await Bounded.run(seconds: timeout, { launch($0) }) else { return }
            policy.worked(stretch)
            save()
        }
        return true
    }

    private func save() { defaults.set(try? JSONEncoder().encode(policy), forKey: Self.key) }
}

/// What the "Start Workout" shortcut does. Arriving at the gym is not starting: without a template it only opens Start.
public enum StartIntentPlan: Equatable, Sendable {
    case openWorkout
    case openStart
    case start(UUID)

    /// `template`: the one picked in the shortcut; `known`: the templates that exist now (it may have been deleted).
    public static func decide(hasActiveWorkout: Bool, template: UUID?, known: [UUID]) -> StartIntentPlan {
        if hasActiveWorkout { return .openWorkout }
        guard let template, known.contains(template) else { return .openStart }
        return .start(template)
    }
}
