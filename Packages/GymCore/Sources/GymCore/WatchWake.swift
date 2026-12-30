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

/// When the phone may wake the watch app for a workout: once at its start, once more at the first set ticked after that if
/// the first try did not work, then never again for that workout. Kept on disk, so a relaunch does not start over.
public struct WatchWakePolicy: Codable, Equatable, Sendable {
    public static let maxTries = 2
    /// Only right after a start or a tick: an old open workout does not wake the watch because the app was opened.
    public static let freshFor: TimeInterval = 600

    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var tries = 0
        var lastTry: Date?
        var worked = false
    }
    private var entries: [Entry] = []

    public init() {}

    public func tries(for id: UUID) -> Int { entries.first { $0.id == id }?.tries ?? 0 }

    public func isSettled(_ id: UUID) -> Bool {
        entries.first { $0.id == id }.map { $0.worked || $0.tries >= Self.maxTries } ?? false
    }

    /// True at most twice per workout; counts the try.
    public mutating func shouldTry(_ id: UUID, startedAt: Date, lastTick: Date?, now: Date = Date()) -> Bool {
        guard !isSettled(id) else { return false }
        var entry = entries.first { $0.id == id } ?? Entry(id: id)
        func fresh(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) < Self.freshFor } ?? false }
        if let lastTry = entry.lastTry {
            guard let lastTick, lastTick > lastTry, fresh(lastTick) else { return false }
        } else {
            guard fresh(startedAt) || fresh(lastTick) else { return false }
        }
        entry.tries += 1
        entry.lastTry = now
        entries = Array((entries.filter { $0.id != id } + [entry]).suffix(20))
        return true
    }

    public mutating func worked(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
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
    public func note(_ id: UUID, startedAt: Date, lastTick: Date?, now: Date = Date()) -> Bool {
        guard !policy.isSettled(id), isAllowed(), policy.shouldTry(id, startedAt: startedAt, lastTick: lastTick, now: now) else { return false }
        save()
        Task { [timeout, launch] in
            guard await Bounded.run(seconds: timeout, { launch($0) }) else { return }
            policy.worked(id)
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
