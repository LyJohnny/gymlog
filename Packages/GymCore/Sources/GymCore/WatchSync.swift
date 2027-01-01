import Foundation

/// Everything the watch shows, built by the phone (the source of truth) and sent over WatchConnectivity.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public struct Template: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        /// e.g. "Chest Press (Machine), Lat Pulldown (Cable)".
        public var summary: String
        public var lastPerformedAt: Date?

        public init(id: UUID, name: String, summary: String, lastPerformedAt: Date?) {
            self.id = id
            self.name = name
            self.summary = summary
            self.lastPerformedAt = lastPerformedAt
        }
    }

    public struct SetItem: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var order: Int
        public var type: SetType
        public var weight: Double?
        public var reps: Int?
        public var placeholderWeight: Double?
        public var placeholderReps: Int?
        public var isDone: Bool
        public var restSeconds: Int

        public init(id: UUID, order: Int, type: SetType = .normal, weight: Double? = nil, reps: Int? = nil,
                    placeholderWeight: Double? = nil, placeholderReps: Int? = nil, isDone: Bool = false, restSeconds: Int = 0) {
            self.id = id
            self.order = order
            self.type = type
            self.weight = weight
            self.reps = reps
            self.placeholderWeight = placeholderWeight
            self.placeholderReps = placeholderReps
            self.isDone = isDone
            self.restSeconds = restSeconds
        }

        /// Entered value, else the placeholder.
        public var shownWeight: Double? { weight ?? placeholderWeight }
        public var shownReps: Int? { reps ?? placeholderReps }
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public var name: String
        /// Digital Crown step in the snapshot's `weightUnit`: 2.5 lb / 1.25 kg for dumbbells, 5 lb / 2.5 kg otherwise.
        public var weightStep: Double
        public var sets: [SetItem]

        public init(name: String, weightStep: Double, sets: [SetItem]) {
            self.name = name
            self.weightStep = weightStep
            self.sets = sets
        }
    }

    public struct ActiveWorkout: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var startedAt: Date
        public var exercises: [Exercise]
        /// Start of the current active stretch (the last resume, else `startedAt`); the watch's Health session for it
        /// starts here. nil from phones before pausing existed.
        public var stretchStart: Date?
        /// When the workout was last paused (before the current stretch), if ever.
        public var lastPausedAt: Date?

        public init(id: UUID, name: String, startedAt: Date, exercises: [Exercise], stretchStart: Date? = nil,
                    lastPausedAt: Date? = nil) {
            self.id = id
            self.name = name
            self.startedAt = startedAt
            self.exercises = exercises
            self.stretchStart = stretchStart
            self.lastPausedAt = lastPausedAt
        }
    }

    /// A paused workout and when it was paused (the watch ends that workout's Health session there).
    public struct PausedWorkout: Codable, Equatable, Sendable {
        public var id: UUID
        public var pausedAt: Date
        public init(id: UUID, pausedAt: Date) {
            self.id = id
            self.pausedAt = pausedAt
        }
    }

    /// A workout that is over: when it really ended (Finish may put that in the past, `ForgottenWorkout`), or that it was
    /// discarded. With what the watch writes on its Health workout.
    public struct EndedWorkout: Codable, Equatable, Sendable {
        public var id: UUID
        /// nil: discarded, nothing of it may stay in Health.
        public var endedAt: Date?
        public var name: String
        public var setCount: Int
        /// lb, like the phone's summary.
        public var volume: Double

        public init(id: UUID, endedAt: Date?, name: String = "", setCount: Int = 0, volume: Double = 0) {
            self.id = id
            self.endedAt = endedAt
            self.name = name
            self.setCount = setCount
            self.volume = volume
        }
    }

    /// The set the watch is on: first unfinished set in workout order.
    public struct Position: Equatable, Sendable {
        public var exerciseIndex: Int
        public var setIndex: Int
        /// 1-based "Set 2 of 4".
        public var number: Int
        public var count: Int
    }

    /// Same order as the phone's Start screen.
    public var templates: [Template]
    public var active: ActiveWorkout?
    public var rest: RestTimerState?
    /// Ids of the most recent commands the phone has processed (newest last), so the watch can drop them from its queue.
    public var processedCommandIDs: [UUID]
    public var generatedAt: Date
    /// Paused workouts (nil from phones before pausing existed).
    public var paused: [PausedWorkout]?
    /// The last few workouts that were finished or discarded, newest last (nil from phones before this existed).
    public var ended: [EndedWorkout]?
    /// The phone's Settings choice; weights in the snapshot stay lb (nil from phones before units existed: lb).
    public var weightUnit: WeightUnit?

    public init(templates: [Template] = [], active: ActiveWorkout? = nil, rest: RestTimerState? = nil,
                processedCommandIDs: [UUID] = [], generatedAt: Date = Date(), paused: [PausedWorkout]? = nil,
                ended: [EndedWorkout]? = nil, weightUnit: WeightUnit? = nil) {
        self.weightUnit = weightUnit
        self.paused = paused
        self.ended = ended
        self.templates = templates
        self.active = active
        self.rest = rest
        self.processedCommandIDs = processedCommandIDs
        self.generatedAt = generatedAt
    }

    public var position: Position? {
        guard let active else { return nil }
        for (e, exercise) in active.exercises.enumerated() {
            if let s = exercise.sets.firstIndex(where: { !$0.isDone }) {
                return Position(exerciseIndex: e, setIndex: s, number: s + 1, count: exercise.sets.count)
            }
        }
        return nil
    }

    public var remainingSetCount: Int {
        active?.exercises.reduce(0) { $0 + $1.sets.filter { !$0.isDone }.count } ?? 0
    }

    /// Next unfinished set's text after the given position, e.g. "90 lb x 8 (set 3 of 4)" or
    /// "Lat Pulldown - 100 lb x 10 (set 1 of 3)" when the exercise is done.
    public func nextSetText(afterExercise e: Int, set s: Int) -> String {
        guard let active, active.exercises.indices.contains(e) else { return "" }
        let sets = active.exercises[e].sets
        if let i = sets.indices.dropFirst(s + 1).first(where: { !sets[$0].isDone }) {
            return WorkoutLogic.nextSetText(weight: sets[i].shownWeight, reps: sets[i].shownReps, number: i + 1, count: sets.count)
        }
        for next in active.exercises.dropFirst(e + 1) {
            if let i = next.sets.firstIndex(where: { !$0.isDone }) {
                return "\(next.name) - " + WorkoutLogic.nextSetText(weight: next.sets[i].shownWeight, reps: next.sets[i].shownReps,
                                                                     number: i + 1, count: next.sets.count)
            }
        }
        return "Last set done"
    }

    /// Optimistic UI: the snapshot as it will look once the phone applies `command`. Commands the watch cannot predict
    /// (start a template, request a snapshot) leave it unchanged. Applying the same command twice changes nothing more.
    /// A command for another workout or another rest timer changes nothing (same rule as the phone).
    public func applying(_ command: WatchCommand, now: Date = Date()) -> WatchSnapshot {
        var s = self
        guard command.applies(toWorkout: active?.id, rest: rest) else { return s }
        switch command.action {
        case .startTemplate, .requestSnapshot:
            break
        case let .completeSet(_, setID, weight, reps):
            guard var active = s.active else { break }
            for e in active.exercises.indices {
                guard let i = active.exercises[e].sets.firstIndex(where: { $0.id == setID }) else { continue }
                var set = active.exercises[e].sets[i]
                guard !set.isDone else { return s }
                set.weight = weight ?? set.shownWeight
                set.reps = reps ?? set.shownReps
                set.isDone = true
                active.exercises[e].sets[i] = set
                s.active = active
                if set.restSeconds > 0 {
                    s.rest = .start(seconds: TimeInterval(set.restSeconds), now: now, setID: setID,
                                    exerciseName: active.exercises[e].name, nextSetText: s.nextSetText(afterExercise: e, set: i),
                                    workoutName: active.name, workoutStartedAt: active.startedAt)
                } else {
                    s.rest = nil
                }
                return s
            }
        case .skipRest:
            s.rest = nil
        case let .adjustRest(_, _, seconds):
            s.rest = s.rest?.adjusted(by: TimeInterval(seconds), now: now)
        case .finish:
            s.active = nil
            s.rest = nil
        }
        return s
    }

    /// A fresh phone snapshot with the watch's still-unprocessed commands replayed on top (in order).
    public func reconciled(with pending: [WatchCommand], now: Date = Date()) -> WatchSnapshot {
        let processed = Set(processedCommandIDs)
        return pending.filter { !processed.contains($0.id) }.reduce(self) { $0.applying($1, now: now) }
    }
}

/// A watch -> phone request. `id` makes replays harmless: the phone ignores ids it has already processed.
public struct WatchCommand: Codable, Equatable, Sendable, Identifiable {
    /// Workout-bound actions carry the workout id (rest actions also the rest timer's set id) so a command queued for
    /// one workout or timer can never act on a later one.
    public enum Action: Codable, Equatable, Sendable {
        case startTemplate(id: UUID)
        /// nil weight/reps = take the placeholder.
        case completeSet(workoutID: UUID, setID: UUID, weight: Double?, reps: Int?)
        case skipRest(workoutID: UUID, setID: UUID?)
        case adjustRest(workoutID: UUID, setID: UUID?, seconds: Int)
        case finish(workoutID: UUID, discardUnfinished: Bool)
        case requestSnapshot
    }

    public var id: UUID
    public var action: Action
    public var sentAt: Date

    public init(id: UUID = UUID(), _ action: Action, sentAt: Date = Date()) {
        self.id = id
        self.action = action
        self.sentAt = sentAt
    }

    /// Whether the command targets the current state: the active workout's id, and for rest commands a running rest
    /// timer with the same set id. Start and snapshot requests always apply.
    public func applies(toWorkout workoutID: UUID?, rest: RestTimerState?) -> Bool {
        switch action {
        case .startTemplate, .requestSnapshot:
            return true
        case let .completeSet(id, _, _, _), let .finish(id, _):
            return id == workoutID
        case let .skipRest(id, setID), let .adjustRest(id, setID, _):
            guard id == workoutID, let rest else { return false }
            return rest.setID == setID
        }
    }
}

/// WatchConnectivity payload keys and coding (dictionaries must hold plist types, so values travel as JSON `Data`).
public enum WatchWire {
    public static let snapshotKey = "snapshot"
    public static let commandKey = "command"

    public static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
    public static func decode<T: Decodable>(_ type: T.Type, from payload: [String: Any], key: String) -> T? {
        guard let data = payload[key] as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Phone-side memory of processed command ids (bounded, newest last). Pure so it can be tested.
public struct WatchCommandLog: Codable, Equatable, Sendable {
    public static let limit = 100
    public private(set) var ids: [UUID] = []

    public init(ids: [UUID] = []) { self.ids = ids }

    /// Records the id; returns false when it was already processed (the caller must then do nothing).
    public mutating func markProcessed(_ id: UUID) -> Bool {
        guard !ids.contains(id) else { return false }
        ids.append(id)
        if ids.count > Self.limit { ids.removeFirst(ids.count - Self.limit) }
        return true
    }

    /// A queued "start" delivered long after it was tapped would surprise him; drop it.
    public static func isStale(_ command: WatchCommand, now: Date = Date()) -> Bool {
        if case .startTemplate = command.action { return now.timeIntervalSince(command.sentAt) > 15 * 60 }
        return false
    }
}
