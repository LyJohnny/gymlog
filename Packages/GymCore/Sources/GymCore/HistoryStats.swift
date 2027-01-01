import Foundation
import SwiftData

/// Read-only queries for the History and Exercises screens.
public enum HistoryStats {
    /// One finished session of an exercise, for charts (oldest first).
    public struct SessionPoint: Identifiable, Equatable, Sendable {
        public let date: Date
        /// Best est. 1RM of the session; nil when every set was over 12 reps.
        public let bestOneRM: Double?
        public let maxWeight: Double
        public let volume: Double
        /// Reps of the session's best set.
        public let bestSetReps: Int
        public var id: Date { date }
    }

    /// Best actual lift at an exact rep count, next to the weight predicted from the best est. 1RM.
    public struct RepBest: Identifiable, Equatable, Sendable {
        public let reps: Int
        /// Heaviest weight lifted for exactly `reps` reps (nil = never done).
        public let actualWeight: Double?
        /// When the actual best was lifted.
        public let actualDate: Date?
        /// Inverse Brzycki from the all-time best est. 1RM (nil without any 1RM).
        public let predictedWeight: Double?
        public var id: Int { reps }
    }

    /// Exercise name -> number of finished workouts containing it. One fetch, grouped in memory.
    public static func timesPerformed(in context: ModelContext) -> [String: Int] {
        let entries = (try? context.fetch(FetchDescriptor<WorkoutExercise>())) ?? []
        var counts: [String: Int] = [:]
        for entry in entries where entry.workout?.endedAt != nil {
            if let name = entry.exercise?.name { counts[name, default: 0] += 1 }
        }
        return counts
    }

    /// Chart points for every finished session of `exercise` that has at least one counting set, oldest first.
    public static func sessionPoints(for exercise: Exercise) -> [SessionPoint] {
        Stats.history(for: exercise).reversed().compactMap { entry in
            guard let date = entry.workout?.startedAt else { return nil }
            let sets = entry.sets.filter(Stats.counts)
            guard !sets.isEmpty else { return nil }
            let oneRMs = sets.compactMap { Stats.oneRepMax(weight: $0.weight ?? 0, reps: $0.reps ?? 0) }.filter { $0 > 0 }
            return SessionPoint(date: date, bestOneRM: oneRMs.max(), maxWeight: sets.map { $0.weight ?? 0 }.max() ?? 0,
                                volume: Stats.volume(sets), bestSetReps: Stats.bestSet(sets)?.reps ?? 0)
        }
    }

    /// Weight predicted for `reps` reps from a 1RM (inverse Brzycki); nil outside 1...12.
    public static func predictedWeight(oneRM: Double, reps: Int) -> Double? {
        guard reps >= 1, reps <= 12 else { return nil }
        return reps == 1 ? oneRM : oneRM * Double(37 - reps) / 36
    }

    /// Rows for rep counts 1...12 from finished sessions of `exercise`.
    public static func repBests(for exercise: Exercise) -> [RepBest] {
        var best: [Int: (Double, Date)] = [:]
        var bestOneRM: Double?
        for entry in exercise.workoutEntries {
            guard let workout = entry.workout, workout.endedAt != nil else { continue }
            for set in entry.sets where Stats.counts(set) {
                let w = set.weight ?? 0, r = set.reps ?? 0
                guard w > 0 else { continue }
                if let e = Stats.oneRepMax(weight: w, reps: r) { bestOneRM = max(bestOneRM ?? 0, e) }
                if r <= 12, w > (best[r]?.0 ?? 0) { best[r] = (w, workout.startedAt) }
            }
        }
        return (1...12).map { r in
            RepBest(reps: r, actualWeight: best[r]?.0, actualDate: best[r]?.1,
                    predictedWeight: bestOneRM.flatMap { predictedWeight(oneRM: $0, reps: r) })
        }
    }

    // MARK: Exercise detail

    /// One finished session of an exercise as the detail's History tab shows it: plain values, so scrolling never
    /// touches the store.
    public struct ExerciseSession: Identifiable, Equatable, Sendable {
        public struct SetLine: Identifiable, Equatable, Sendable {
            public let id: UUID
            public let type: SetType
            /// Position among the working sets (warm-ups don't count).
            public let number: Int
            /// "90 lb x 9"
            public let text: String
            public let isPR: Bool
            /// "1RM 116"; nil for warm-ups and sets without an estimate.
            public let oneRM: String?
        }

        public let id: PersistentIdentifier
        public let workoutName: String
        public let date: Date
        /// The zone the workout was done in (`Workout.timeZone`).
        public let timeZone: TimeZone
        public let sets: [SetLine]
    }

    /// Every finished session of `exercise`, newest first.
    public static func sessions(for exercise: Exercise) -> [ExerciseSession] {
        Stats.history(for: exercise).map { entry in
            var working = 0
            let records = Set(Stats.recordSets(entry).map(\.id))
            let lines = entry.sortedSets.map { set in
                let number = working + 1
                let warmup = set.type == .warmup
                if !warmup { working += 1 }
                let estimate = warmup ? nil : Stats.oneRepMax(weight: set.weight ?? 0, reps: set.reps ?? 0)
                return ExerciseSession.SetLine(id: set.id, type: set.type, number: number,
                                               text: Fmt.set(weight: set.weight, reps: set.reps), isPR: records.contains(set.id),
                                               oneRM: estimate.flatMap { $0 > 0 ? "1RM \(Fmt.weight(lb: $0, whole: true))" : nil })
            }
            return ExerciseSession(id: entry.persistentModelID, workoutName: entry.workout?.name ?? "",
                                   date: entry.workout?.startedAt ?? .distantPast,
                                   timeZone: entry.workout?.timeZone ?? Workout.homeTimeZone, sets: lines)
        }
    }

    /// Everything the exercise detail's History, Charts and Records tabs show.
    public struct ExerciseSummary: Sendable {
        public var sessions: [ExerciseSession] = []
        public var points: [SessionPoint] = []
        public var repBests: [RepBest] = []
        public var records = ExerciseRecords()
        public init() {}
    }

    /// The summary of the saved exercise with this `id`, worked out on a background context.
    public static func summary(exerciseID: UUID, container: ModelContainer) async -> ExerciseSummary {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var summary = ExerciseSummary()
            let fetch = FetchDescriptor<Exercise>(predicate: #Predicate { $0.id == exerciseID })
            guard let exercise = try? context.fetch(fetch).first else { return summary }
            summary.sessions = sessions(for: exercise)
            summary.points = sessionPoints(for: exercise)
            summary.repBests = repBests(for: exercise)
            summary.records = Stats.records(for: exercise)
            return summary
        }.value
    }

    // MARK: Search and filter

    /// What narrows the History list.
    public enum Match: Hashable, Sendable {
        /// Text in the workout's name or in one of its exercises' names.
        case text(String)
        case exercise(String)
        case bodyPart(BodyPart)
    }

    /// `workoutIDs` on a background context, after `debounce`. Throws `CancellationError` when the calling task was
    /// cancelled at any point (a newer keystroke), so a slow old search can never replace a newer one's results (on the
    /// main actor: nothing can slip in between that check and the caller using the result).
    @MainActor public static func search(_ match: Match, debounce: Duration = .zero, container: ModelContainer) async throws -> Set<PersistentIdentifier> {
        if debounce > .zero { try await Task.sleep(for: debounce) }
        let work = Task.detached(priority: .userInitiated) { workoutIDs(match, in: ModelContext(container)) }
        let ids = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        try Task.checkCancellation()
        return ids
    }

    /// Persistent IDs of the finished workouts that `match`. Stops early (with a partial result) when cancelled.
    public static func workoutIDs(_ match: Match, in context: ModelContext) -> Set<PersistentIdentifier> {
        var ids = Set<PersistentIdentifier>()
        let exercises: FetchDescriptor<Exercise>
        switch match {
        case .text(let query):
            let q = query.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { return [] }
            let byName = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil && $0.name.localizedStandardContains(q) })
            for w in (try? context.fetch(byName)) ?? [] { ids.insert(w.persistentModelID) }
            exercises = FetchDescriptor(predicate: #Predicate { $0.name.localizedStandardContains(q) })
        case .exercise(let name):
            exercises = FetchDescriptor(predicate: #Predicate { $0.name == name })
        case .bodyPart(let part):
            let raw = part.rawValue
            exercises = FetchDescriptor(predicate: #Predicate { $0.bodyPartRaw == raw })
        }
        for exercise in (try? context.fetch(exercises)) ?? [] {
            for entry in exercise.workoutEntries {
                if Task.isCancelled { return ids }
                if let w = entry.workout, w.endedAt != nil { ids.insert(w.persistentModelID) }
            }
        }
        return ids
    }

    /// Persistent IDs of finished workouts whose name, or one of whose exercises' names, contains `query`.
    public static func workoutIDs(matching query: String, in context: ModelContext) -> Set<PersistentIdentifier> {
        workoutIDs(.text(query), in: context)
    }
}

/// History's workouts grouped by day, month and week. Reading every start date costs a few ms, so it happens once per
/// list, not once per redraw; a search only filters the groups. Main thread only (it holds model objects).
public final class HistoryGroups {
    public struct Day: Identifiable {
        public let date: Date
        public let workouts: [Workout]
        public var id: Date { date }
    }

    public struct Month: Identifiable {
        public let date: Date
        public var days: [Day]
        public var id: Date { date }
    }

    private struct Group {
        let date: Date
        let month: Date
        let workouts: [Workout]
        let ids: [PersistentIdentifier]
    }

    private var source: [Workout] = []
    private var groups: [Group] = []
    private var filtered: (sets: [Set<PersistentIdentifier>], months: [Month])?
    private var weeks: [Date: [Day]]?

    public init() {}

    /// Call when a start date may have changed (adding, removing or reordering workouts is noticed without it).
    public func invalidate() { source = []; groups = []; filtered = nil; weeks = nil }

    private func update(_ workouts: [Workout]) {
        guard workouts.count != source.count || !zip(workouts, source).allSatisfy({ $0 === $1 }) else { return }
        invalidate()
        source = workouts
        let cal = Stats.calendar
        var start = 0
        var date: Date?
        func flush(_ end: Int) {
            guard let date, start < end else { return }
            let list = Array(workouts[start..<end])
            groups.append(Group(date: date, month: cal.dateInterval(of: .month, for: date)!.start, workouts: list,
                                ids: list.map(\.persistentModelID)))
        }
        for (i, w) in workouts.enumerated() {
            let d = cal.startOfDay(for: w.startedAt)
            if d != date { flush(i); start = i; date = d }
        }
        flush(workouts.count)
    }

    /// Month sections of `workouts` (newest first), only those in every one of `sets`.
    public func months(_ workouts: [Workout], in sets: [Set<PersistentIdentifier>] = []) -> [Month] {
        update(workouts)
        if let filtered, filtered.sets == sets { return filtered.months }
        var result: [Month] = []
        for g in groups {
            let list = sets.isEmpty ? g.workouts : zip(g.workouts, g.ids).filter { w in sets.allSatisfy { $0.contains(w.1) } }.map(\.0)
            guard !list.isEmpty else { continue }
            if result.last?.date != g.month { result.append(Month(date: g.month, days: [])) }
            result[result.count - 1].days.append(Day(date: g.date, workouts: list))
        }
        filtered = (sets, result)
        return result
    }

    /// Gym days of the week starting `weekStart`, oldest first, each day's workouts oldest first.
    public func days(inWeek weekStart: Date, of workouts: [Workout]) -> [Day] {
        update(workouts)
        if weeks == nil {
            let cal = Stats.calendar
            var byWeek: [Date: [Day]] = [:]
            for g in groups.reversed() {
                guard let week = cal.dateInterval(of: .weekOfYear, for: g.date)?.start else { continue }
                byWeek[week, default: []].append(Day(date: g.date, workouts: g.workouts.reversed()))
            }
            weeks = byWeek
        }
        return weeks?[weekStart] ?? []
    }

    /// The workouts of one calendar day, oldest first.
    public func workouts(on date: Date, of workouts: [Workout]) -> [Workout] {
        update(workouts)
        return groups.first { $0.date == date }?.workouts.reversed() ?? []
    }
}
