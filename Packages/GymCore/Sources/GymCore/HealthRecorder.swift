import Foundation

/// The rules of the watch's Health workout, with no HealthKit in them so they can be tested: when to start, end, discard
/// or delete one, and at which time. `WorkoutManager` (watch) carries out the actions and keeps this value on disk, so a
/// crash in the middle can be picked up again.
///
/// One Health workout per active stretch (`HealthSessionPlan`): pausing ends it, resuming starts the next.
public struct HealthRecorder: Codable, Equatable, Sendable {
    /// Nothing changed for this long: he left. Same rule as the phone's (`ForgottenWorkout`): the workout ended at the last
    /// set ticked before the break, whatever comes after it.
    public static let quietCap = ForgottenWorkout.staleAfter
    /// Finish tapped on the watch: how long to wait for the phone's real end time. A Finish that reaches the phone later
    /// than this is dropped there (`WatchReplay.finishWindow`).
    public static let confirmWindow: TimeInterval = 120
    /// Woken by the phone, but its workout never arrived: give up after this.
    public static let provisionalWindow: TimeInterval = 300
    /// A session that broke off sooner than this recorded nothing worth keeping.
    public static let minimumRecorded: TimeInterval = 60

    /// What the saved Health workout is labelled with.
    public struct Summary: Codable, Equatable, Sendable {
        public var workoutID: UUID
        public var name: String
        public var setCount: Int
        public var volume: Double
    }

    public struct Save: Codable, Equatable, Sendable {
        public var end: Date
        public var summary: Summary
    }

    public enum Action: Equatable, Sendable {
        case start(at: Date)
        case end(Save)
        /// End the session and save nothing.
        case discard
        /// Delete what was already saved for this workout (paused, then discarded).
        case delete(UUID)

        public var endsSession: Bool {
            switch self {
            case .end, .discard: true
            case .start, .delete: false
            }
        }
    }

    struct Running: Codable, Equatable, Sendable {
        /// nil: woken by the phone, its workout is not here yet.
        var stretch: HealthStretch?
        var startedAt: Date
        /// The last time he changed anything, else the start.
        var lastActivity: Date
        /// When each set was ticked, as far as this stretch saw it.
        var ticks: [UUID: Date] = [:]
        /// The workout vanished here (Finish on the watch) and the phone has not said how it ended.
        var goneAt: Date?
        var workout: WatchSnapshot.ActiveWorkout?
    }

    private(set) var running: Running?
    /// Being saved right now; kept until `closed`, so a crash in between can finish the job.
    public private(set) var closing: Save?
    private var lastEnd: Date?
    /// Stretches that began up to here are left alone: the session was taken over, or the cap ended it.
    private var blockedUntil: Date?
    private var saved: [UUID] = []
    private var lastGenerated: Date?

    public init() {}

    public var isRunning: Bool { running != nil }
    /// A session of ours may be alive in the system (after a crash).
    public var mayNeedRecovery: Bool { running != nil || closing != nil }

    // MARK: Events

    /// The watch has a new picture of the workout. Same snapshot twice: nothing the second time.
    public mutating func update(_ s: WatchSnapshot, now: Date = Date()) -> [Action] {
        defer { lastGenerated = max(lastGenerated ?? .distantPast, s.generatedAt) }
        var actions: [Action] = []
        for ended in s.ended ?? [] where ended.endedAt == nil && saved.contains(ended.id) {
            saved.removeAll { $0 == ended.id }
            actions.append(.delete(ended.id))
        }
        if let r = running {
            guard let stretch = r.stretch else { return actions + adopt(s, r, now: now) }
            if let active = s.active, let target = HealthSessionPlan.target(s), Self.continues(stretch, active, target) {
                if let end = follow(active, target, s, now: now) { actions.append(end) }
                return actions
            }
            guard let end = close(r, stretch, s, now: now) else { return actions }
            actions.append(end)
        }
        if let start = begin(s, now: now) { actions.append(start) }
        return actions
    }

    /// The phone woke this app for a workout. Usually `update` already started it; without a snapshot the session starts
    /// anyway (it is what keeps the app running long enough to get one) and `update` names it.
    public mutating func woken(_ s: WatchSnapshot, now: Date = Date()) -> [Action] {
        guard running == nil else { return [] }
        if let target = HealthSessionPlan.target(s), isBlocked(target), now.timeIntervalSince(s.generatedAt) < 600 { return [] }
        running = Running(stretch: nil, startedAt: now, lastActivity: now)
        return [.start(at: now)]
    }

    /// Time passing (called every minute while a session runs).
    public mutating func tick(now: Date = Date()) -> [Action] {
        guard let r = running else { return [] }
        guard let stretch = r.stretch else {
            guard now.timeIntervalSince(r.startedAt) > Self.provisionalWindow else { return [] }
            running = nil
            return [.discard]
        }
        if let goneAt = r.goneAt {
            guard now.timeIntervalSince(goneAt) > Self.confirmWindow else { return [] }
            // Noticed only after a break (the watch slept): he left at the last set, like the cap.
            if goneAt.timeIntervalSince(r.lastActivity) > Self.quietCap { return [finishAtLastSet(r, stretch, now: now)] }
            return [finish(r, at: goneAt, Self.summary(r, stretch), now: now)]
        }
        guard now.timeIntervalSince(r.lastActivity) > Self.quietCap else { return [] }
        blockedUntil = now
        return [finishAtLastSet(r, stretch, now: now)]
    }

    /// The system ended the session (another app started a workout, or an error). Never tried again for this stretch. Ends
    /// like the cap, at the last set: this may be noticed hours later. `recorded`: how long it really ran.
    public mutating func lost(recorded: TimeInterval, now: Date = Date()) -> [Action] {
        guard let r = running else { return [] }
        blockedUntil = now
        guard let stretch = r.stretch, recorded >= Self.minimumRecorded else {
            running = nil
            return [.discard]
        }
        return [finishAtLastSet(r, stretch, now: now)]
    }

    /// The session could not start now, but may later (app in the background), or a crashed one is gone.
    public mutating func forget() {
        running = nil
        closing = nil
    }

    /// A crash left a session that was being saved; what was to start after it never did, so the next snapshot starts it.
    public mutating func forgetRunning() { running = nil }

    /// The session of `closing` is saved, or could not be.
    public mutating func closed(_ save: Save) {
        if closing == save { closing = nil }
    }

    // MARK: Rules

    private func isBlocked(_ stretch: HealthStretch) -> Bool { blockedUntil.map { stretch.start <= $0 } ?? false }

    /// The same stretch as before. A start he moved ("Adjust Start/End Time") is still the same one; a pause since then
    /// is not.
    private static func continues(_ running: HealthStretch, _ active: WatchSnapshot.ActiveWorkout, _ target: HealthStretch) -> Bool {
        guard active.id == running.id else { return false }
        return target == running || (active.lastPausedAt.map { $0 < running.start } ?? true)
    }

    /// An action only when this news comes after a break: then the workout ended before it.
    private mutating func follow(_ active: WatchSnapshot.ActiveWorkout, _ target: HealthStretch, _ s: WatchSnapshot, now: Date) -> Action? {
        guard var r = running else { return nil }
        r.stretch = target
        r.goneAt = nil
        if let before = r.workout, Self.content(before) != Self.content(active) {
            // News from the phone happened when it was sent, a tap here just now.
            let at = s.generatedAt > lastGenerated ?? .distantPast ? min(now, s.generatedAt) : now
            if at.timeIntervalSince(r.lastActivity) > Self.quietCap {
                blockedUntil = now
                return finishAtLastSet(r, target, now: now)
            }
            r.lastActivity = max(r.lastActivity, at)
            let before = Self.done(before), done = Self.done(active)
            r.ticks = r.ticks.filter { done.contains($0.key) }
            for id in done.subtracting(before) { r.ticks[id] = Self.tickTime(id, s, at: at) }
        }
        r.workout = active
        running = r
        return nil
    }

    /// The rest a tick starts carries its exact time.
    private static func tickTime(_ id: UUID, _ s: WatchSnapshot, at: Date) -> Date {
        guard let rest = s.rest, rest.setID == id else { return at }
        return min(at, rest.startedAt)
    }

    private static func done(_ w: WatchSnapshot.ActiveWorkout) -> Set<UUID> {
        Set(w.exercises.flatMap(\.sets).filter(\.isDone).map(\.id))
    }

    private mutating func begin(_ s: WatchSnapshot, now: Date) -> Action? {
        guard running == nil, let target = startable(s, now: now) else { return nil }
        let at = min(now, max(target.start, lastEnd ?? .distantPast))
        running = Self.running(target, s, startedAt: at, now: now)
        return .start(at: at)
    }

    /// The active stretch, unless it is blocked or began too long ago: then nobody knows here when he last trained.
    private func startable(_ s: WatchSnapshot, now: Date) -> HealthStretch? {
        guard let target = HealthSessionPlan.target(s), !isBlocked(target),
              now.timeIntervalSince(target.start) <= Self.quietCap else { return nil }
        return target
    }

    private static func running(_ target: HealthStretch, _ s: WatchSnapshot, startedAt: Date, now: Date) -> Running {
        var r = Running(stretch: target, startedAt: startedAt, lastActivity: startedAt, workout: s.active)
        let done = s.active.map(done) ?? []
        if let rest = s.rest, let id = rest.setID, done.contains(id), rest.startedAt >= target.start {
            r.ticks[id] = min(now, rest.startedAt)
        } else if !done.isEmpty, s.active?.lastPausedAt == nil {
            // Joined late: some time before this snapshot. After a pause they may all be from before it.
            for id in done { r.ticks[id] = min(now, s.generatedAt) }
        }
        r.lastActivity = max(startedAt, r.ticks.values.max() ?? startedAt)
        return r
    }

    /// Woken, and now there is a snapshot: take its workout, or stop if it says (after the wake) that there is none.
    private mutating func adopt(_ s: WatchSnapshot, _ r: Running, now: Date) -> [Action] {
        if let target = startable(s, now: now) {
            running = Self.running(target, s, startedAt: r.startedAt, now: now)
            return []
        }
        guard s.active == nil, s.generatedAt > r.startedAt else { return [] }
        running = nil
        return [.discard]
    }

    /// How the running stretch ended according to `s`; nil: not known yet, keep recording.
    private mutating func close(_ r: Running, _ stretch: HealthStretch, _ s: WatchSnapshot, now: Date) -> Action? {
        if let ended = s.ended?.last(where: { $0.id == stretch.id }) {
            guard let end = ended.endedAt else {
                running = nil
                return .discard
            }
            return finish(r, at: end, Summary(workoutID: ended.id, name: ended.name, setCount: ended.setCount, volume: ended.volume), now: now)
        }
        let isPaused = s.paused?.contains { $0.id == stretch.id } ?? false
        if isPaused || s.active?.id == stretch.id {
            let end = HealthSessionPlan.step(running: stretch, snapshot: s, now: now)?.endAt ?? now
            return finish(r, at: end, Self.summary(r, stretch), now: now)
        }
        // Another workout runs and nobody said when this one ended.
        if s.active != nil { return finishAtLastSet(r, stretch, now: now) }
        if r.goneAt == nil { running?.goneAt = now }
        return nil
    }

    private mutating func finishAtLastSet(_ r: Running, _ stretch: HealthStretch, now: Date) -> Action {
        guard let last = r.ticks.values.max() else {
            running = nil
            return .discard
        }
        return finish(r, at: last, Self.summary(r, stretch), now: now)
    }

    private mutating func finish(_ r: Running, at end: Date, _ summary: Summary, now: Date) -> Action {
        running = nil
        let end = min(end, now)
        guard end > r.startedAt else { return .discard }
        lastEnd = end
        saved = Array((saved.filter { $0 != summary.workoutID } + [summary.workoutID]).suffix(20))
        let save = Save(end: end, summary: summary)
        closing = save
        return .end(save)
    }

    /// Same counting as the phone (`Stats`): ticked, not a warm-up, with reps.
    private static func summary(_ r: Running, _ stretch: HealthStretch) -> Summary {
        let sets = (r.workout?.exercises ?? []).flatMap(\.sets).filter { $0.isDone && $0.type != .warmup && ($0.reps ?? 0) > 0 }
        return Summary(workoutID: stretch.id, name: r.workout?.name ?? "", setCount: sets.count,
                       volume: sets.reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) })
    }

    private static func content(_ w: WatchSnapshot.ActiveWorkout) -> [String] {
        [w.name] + w.exercises.flatMap { e in
            [e.name] + e.sets.map { "\($0.id) \($0.type.rawValue) \($0.weight ?? -1) \($0.reps ?? -1) \($0.restSeconds) \($0.isDone)" }
        }
    }
}

/// Phone side: remembers which workouts were open, to tell the watch how each one ended (`WatchSnapshot.ended`).
public struct EndedWorkouts: Codable, Equatable, Sendable {
    public static let limit = 5
    public private(set) var open: [UUID] = []
    public private(set) var ended: [WatchSnapshot.EndedWorkout] = []

    public init() {}

    public enum Fate: Equatable, Sendable {
        case ended(WatchSnapshot.EndedWorkout)
        /// No longer in the store: discarded.
        case gone
        /// The store could not say; asked again next time.
        case unknown
    }

    /// `open`: the active and paused workouts now.
    public mutating func note(open now: [UUID], fate: (UUID) -> Fate) {
        var waiting: [UUID] = []
        for id in open where !now.contains(id) {
            switch fate(id) {
            case let .ended(workout): ended.append(workout)
            case .gone: ended.append(.init(id: id, endedAt: nil))
            case .unknown: waiting.append(id)
            }
        }
        ended = Array(ended.suffix(Self.limit))
        open = now + waiting
    }

    /// The store was replaced (restored backup): what is missing now was not discarded by him.
    public mutating func forgetOpen() { open = [] }
}

extension WatchSnapshot.EndedWorkout {
    public init(_ workout: Workout) {
        self.init(id: workout.id, endedAt: workout.endedAt, name: workout.name,
                  setCount: workout.entries.flatMap(\.sets).filter(Stats.counts).count, volume: Stats.volume(workout))
    }
}
