import Foundation

/// Runs a completion-handler call that may never call back: returns false after `seconds`, and nothing is left waiting.
public enum Bounded {
    public static func run(seconds: TimeInterval, _ body: (@escaping @Sendable (Bool) -> Void) -> Void) async -> Bool {
        await run(seconds: seconds, late: false, body)
    }

    /// `late`: the answer when there is none in time.
    public static func run<T: Sendable>(seconds: TimeInterval, late: T, _ body: (@escaping @Sendable (T) -> Void) -> Void) async -> T {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { once.finish(late) }
            body { once.finish($0) }
        }
    }

    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        init(_ continuation: CheckedContinuation<T, Never>) { self.continuation = continuation }

        func finish(_ value: T) {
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

    /// The watch was never asked: that was no try.
    mutating func forget(_ stretch: Stretch) { entries.removeAll { $0.stretch == stretch } }
}

/// Asks the watch app to start, by `WatchWakePolicy`. `note` runs on the main thread at every change of the workout: it
/// returns at once whatever the launch does, and once a stretch is settled it asks nothing any more.
@MainActor
public final class WatchWaker {
    /// What is known without asking Health or the watch.
    public enum Gate: Sendable {
        case open
        /// The switch is off or there is no watch with the app: this stretch is given up.
        case off
        /// The link to the watch is not up yet: decided at the next change.
        case unknown
    }

    public enum Result: Sendable {
        case worked, failed
        /// Health may not be used: this stretch is given up, and it was no try.
        case refused
    }

    /// Must not block; an answer after `deadline` counts as failed.
    public typealias Launch = @MainActor (_ deadline: Date, _ done: @escaping @Sendable (Result) -> Void) -> Void

    public private(set) var policy: WatchWakePolicy
    /// The stretch given up. Not on disk: a relaunch looks once more.
    private var givenUp: WatchWakePolicy.Stretch?
    private let defaults: UserDefaults
    private let timeout: TimeInterval
    private let gate: @MainActor () -> Gate
    private let launch: Launch
    private let refused: @MainActor () -> Void
    private static let key = "watchWakePolicy"

    /// `gate` must be cheap. `refused` is called after a stretch was given up because Health may not be used.
    public init(defaults: UserDefaults, timeout: TimeInterval = 20, gate: @escaping @MainActor () -> Gate, launch: @escaping Launch,
                refused: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.timeout = timeout
        self.gate = gate
        self.launch = launch
        self.refused = refused
        policy = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WatchWakePolicy.self, from: $0) } ?? WatchWakePolicy()
    }

    /// Nothing more happens for this stretch, unless `reconsider`.
    public func isSettled(_ stretch: WatchWakePolicy.Stretch) -> Bool { givenUp == stretch || policy.isSettled(stretch) }

    /// The reason for giving up may be gone (switch turned on, Health allowed, watch paired).
    public func reconsider() { givenUp = nil }

    /// Call on every change of the active workout. True when a try began.
    @discardableResult
    public func note(_ stretch: WatchWakePolicy.Stretch, startedAt: Date, lastTick: Date?, now: Date = Date()) -> Bool {
        guard !isSettled(stretch) else { return false }
        switch gate() {
        case .open: break
        case .unknown: return false
        case .off:
            givenUp = stretch
            return false
        }
        guard policy.shouldTry(stretch, startedAt: startedAt, lastTick: lastTick, now: now) else { return false }
        save()
        Task { [timeout, launch] in
            let deadline = Date().addingTimeInterval(timeout)
            switch await Bounded.run(seconds: timeout, late: .failed, { launch(deadline, $0) }) {
            case .failed: return
            case .worked: policy.worked(stretch)
            case .refused:
                policy.forget(stretch)
                givenUp = stretch
                refused()
            }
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
