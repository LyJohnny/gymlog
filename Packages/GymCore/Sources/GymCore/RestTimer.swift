import Foundation

/// Rest timer as absolute times (never a ticking counter), so it survives backgrounding and app kill.
public struct RestTimerState: Codable, Equatable, Sendable {
    /// When the rest ends (meaningless while paused).
    public var endsAt: Date
    /// Full length in seconds, including +/- adjustments (for the progress bar).
    public var total: TimeInterval
    /// Seconds left when paused; nil while running.
    public var pausedRemaining: TimeInterval?
    /// `SetEntry.id` of the set whose check started this rest.
    public var setID: UUID?
    public var exerciseName: String
    /// e.g. "90 lb x 8 (set 3 of 4)".
    public var nextSetText: String
    /// 1-based number of the next set and the exercise's set count ("set 3 of 4"); nil when there is no next set.
    public var nextSetNumber: Int?
    public var setCount: Int?
    /// Active workout name and start (Live Activity shows them; elapsed time = now - workoutStartedAt).
    public var workoutName: String?
    public var workoutStartedAt: Date?
    /// Seconds rested before "Reset" started the countdown again (nil: never reset).
    public var restedBeforeReset: TimeInterval?

    public init(endsAt: Date, total: TimeInterval, pausedRemaining: TimeInterval? = nil, setID: UUID?,
                exerciseName: String, nextSetText: String, nextSetNumber: Int? = nil, setCount: Int? = nil,
                workoutName: String? = nil, workoutStartedAt: Date? = nil) {
        self.endsAt = endsAt
        self.total = total
        self.pausedRemaining = pausedRemaining
        self.setID = setID
        self.exerciseName = exerciseName
        self.nextSetText = nextSetText
        self.nextSetNumber = nextSetNumber
        self.setCount = setCount
        self.workoutName = workoutName
        self.workoutStartedAt = workoutStartedAt
    }

    /// A running timer of `seconds` starting at `now`.
    public static func start(seconds: TimeInterval, now: Date = Date(), setID: UUID?, exerciseName: String,
                             nextSetText: String, nextSetNumber: Int? = nil, setCount: Int? = nil,
                             workoutName: String? = nil, workoutStartedAt: Date? = nil) -> RestTimerState {
        RestTimerState(endsAt: now.addingTimeInterval(seconds), total: seconds, setID: setID,
                       exerciseName: exerciseName, nextSetText: nextSetText, nextSetNumber: nextSetNumber,
                       setCount: setCount, workoutName: workoutName, workoutStartedAt: workoutStartedAt)
    }

    /// "Reset": back to a full `total`-second rest from `now`, running.
    public func reset(now: Date = Date()) -> RestTimerState {
        var s = self
        s.restedBeforeReset = rested(at: now)
        s.pausedRemaining = nil
        s.endsAt = now.addingTimeInterval(total)
        return s
    }

    public var isPaused: Bool { pausedRemaining != nil }
    /// When the rest started (end minus total). Moves later by the time it was paused; meaningless while paused.
    public var startedAt: Date { endsAt.addingTimeInterval(-total) }

    /// Seconds really rested at `date`: paused time and time after the end don't count, +/- changes and "Reset" do.
    public func rested(at date: Date = Date()) -> TimeInterval {
        (restedBeforeReset ?? 0) + min(total, max(0, total - remaining(at: date)))
    }

    /// Seconds left at `date`, never negative.
    public func remaining(at date: Date = Date()) -> TimeInterval {
        max(0, pausedRemaining ?? endsAt.timeIntervalSince(date))
    }

    public func isFinished(at date: Date = Date()) -> Bool { remaining(at: date) <= 0 }

    /// 1 = full, 0 = done.
    public func progress(at date: Date = Date()) -> Double { total > 0 ? remaining(at: date) / total : 0 }

    /// +/- seconds (e.g. 15 or -15). Remaining never goes below 0; total grows/shrinks with it.
    public func adjusted(by delta: TimeInterval, now: Date = Date()) -> RestTimerState {
        var s = self
        let left = remaining(at: now)
        let applied = max(-left, delta)
        s.total = max(0, total + applied)
        if let paused = pausedRemaining { s.pausedRemaining = paused + applied } else { s.endsAt = endsAt.addingTimeInterval(applied) }
        return s
    }

    public func paused(at now: Date = Date()) -> RestTimerState {
        guard !isPaused else { return self }
        var s = self
        s.pausedRemaining = remaining(at: now)
        return s
    }

    public func resumed(at now: Date = Date()) -> RestTimerState {
        guard let left = pausedRemaining else { return self }
        var s = self
        s.pausedRemaining = nil
        s.endsAt = now.addingTimeInterval(left)
        return s
    }
}

/// Persists the current rest timer in app-group UserDefaults (shared with widgets / Live Activity).
public struct RestTimerStore {
    public static let key = "restTimerState"
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = GymStore.sharedDefaults) { self.defaults = defaults }

    public func load() -> RestTimerState? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(RestTimerState.self, from: data)
    }

    /// Saves, or clears when `state` is nil.
    public func save(_ state: RestTimerState?) {
        if let state, let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
