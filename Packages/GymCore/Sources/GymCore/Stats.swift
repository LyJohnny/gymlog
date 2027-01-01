import Foundation
import SwiftData

public enum Stats {
    /// Monday-first Gregorian calendar in the current time zone (weeks, streaks, gym days).
    public static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = .current
        return c
    }

    // MARK: Volume / 1RM

    /// Sets that count for volume and records: completed, not warm-up, with reps.
    public static func counts(_ set: SetEntry) -> Bool {
        set.isCompleted && set.type != .warmup && (set.reps ?? 0) > 0
    }

    /// Sum of weight x reps of completed non-warm-up sets.
    public static func volume(_ sets: [SetEntry]) -> Double { sets.filter(counts).reduce(0) { $0 + $1.volume } }
    public static func volume(_ entry: WorkoutExercise) -> Double { volume(entry.sets) }
    public static func volume(_ workout: Workout) -> Double { workout.entries.reduce(0) { $0 + volume($1) } }

    /// Brzycki estimate `w * 36 / (37 - reps)`; reps == 1 -> w. Returns nil when reps > 12 (ignored for 1RM records) or reps < 1.
    public static func oneRepMax(weight: Double, reps: Int) -> Double? {
        guard reps >= 1, reps <= 12 else { return nil }
        return reps == 1 ? weight : weight * 36 / Double(37 - reps)
    }

    /// Best set of a list: highest est. 1RM, then highest volume.
    public static func bestSet(_ sets: [SetEntry]) -> SetEntry? {
        sets.filter(counts).max { a, b in
            let ea = oneRepMax(weight: a.weight ?? 0, reps: a.reps ?? 0) ?? 0
            let eb = oneRepMax(weight: b.weight ?? 0, reps: b.reps ?? 0) ?? 0
            return ea != eb ? ea < eb : a.volume < b.volume
        }
    }

    /// Records shown for a workout: its record sets (`recordSets`) across all exercises.
    public static func prCount(_ workout: Workout) -> Int {
        workout.entries.reduce(0) { $0 + recordSets($1).count }
    }

    /// The record-flagged sets of one exercise entry that count as records to show. None on the exercise's first
    /// session: there every set beats nothing, so records start from the second session. The flags themselves
    /// (`computePRs`) are left as they are.
    public static func recordSets(_ entry: WorkoutExercise) -> [SetEntry] {
        let prs = entry.sortedSets.filter(\.isPR)
        return prs.isEmpty || isFirstSession(entry) ? [] : prs
    }

    /// No earlier finished session of the same exercise has a set that counts (completed, not warm-up, with reps). An
    /// earlier entry of the same exercise in the same workout is an earlier session.
    public static func isFirstSession(_ entry: WorkoutExercise) -> Bool {
        guard let exercise = entry.exercise, let workout = entry.workout else { return true }
        return !exercise.workoutEntries.contains { other in
            guard other !== entry, let w = other.workout, w.endedAt != nil else { return false }
            let earlier = w === workout ? other.order < entry.order : w.startedAt < workout.startedAt
            return earlier && other.sets.contains(where: counts)
        }
    }

    // MARK: PRs

    /// Recomputes every set's PR flags in one chronological pass over finished workouts, then saves.
    public static func recomputePRs(in context: ModelContext) throws {
        computePRs(try finishedWorkouts(in: context))
        try context.save()
    }

    static func finishedWorkouts(in context: ModelContext) throws -> [Workout] {
        try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)]))
    }

    /// Sets PR flags on `workouts` (must be sorted by start). A set is a PR when it strictly beats every earlier set
    /// of the same exercise (the first ever set counts). Assisted exercises only get rep PRs.
    public static func computePRs(_ workouts: [Workout]) {
        var records: [PersistentIdentifier: ExerciseRecords] = [:]
        for workout in workouts {
            for entry in workout.sortedEntries {
                guard let exercise = entry.exercise else { continue }
                var rec = records[exercise.persistentModelID] ?? ExerciseRecords()
                flagPRs(in: entry, assisted: exercise.category == .assistedBodyweight, records: &rec)
                records[exercise.persistentModelID] = rec
            }
        }
    }

    /// Same flags as `recomputePRs(in:)` but only for `exercises` (finishing a workout touches only its own exercises,
    /// so this avoids a pass over all history on the main thread). Saves.
    public static func recomputePRs(for exercises: [Exercise], in context: ModelContext) throws {
        var seen = Set<PersistentIdentifier>()
        for exercise in exercises where seen.insert(exercise.persistentModelID).inserted {
            let entries = exercise.workoutEntries
                .filter { $0.workout?.endedAt != nil }
                .sorted { a, b in
                    let sa = a.workout?.startedAt ?? .distantPast, sb = b.workout?.startedAt ?? .distantPast
                    return sa != sb ? sa < sb : a.order < b.order
                }
            var rec = ExerciseRecords()
            for entry in entries { flagPRs(in: entry, assisted: exercise.category == .assistedBodyweight, records: &rec) }
        }
        try context.save()
    }

    /// Flags each set of one exercise entry against the records so far, then adds it to them.
    private static func flagPRs(in entry: WorkoutExercise, assisted: Bool, records rec: inout ExerciseRecords) {
        for set in entry.sortedSets {
            var weight = false, oneRM = false, volume = false, repPR = false
            defer {
                // Only what differs: a set that is written to is saved whole, over an edit made meanwhile elsewhere.
                if set.isWeightPR != weight { set.isWeightPR = weight }
                if set.isOneRMPR != oneRM { set.isOneRMPR = oneRM }
                if set.isVolumePR != volume { set.isVolumePR = volume }
                if set.isRepPR != repPR { set.isRepPR = repPR }
            }
            guard counts(set), let reps = set.reps else { continue }
            let w = set.weight ?? 0
            if !assisted, w > 0 {
                if w > (rec.maxWeight ?? 0) { weight = true }
                if let e = oneRepMax(weight: w, reps: reps), e > (rec.bestOneRM ?? 0) { oneRM = true }
                if set.volume > (rec.maxVolume ?? 0) { volume = true }
            }
            if reps > (rec.bestRepsByWeight[w] ?? 0) { repPR = true }
            rec.add(set)
        }
    }

    // MARK: Per-exercise

    /// All-time bests for an exercise from its finished workouts.
    public static func records(for exercise: Exercise) -> ExerciseRecords {
        var rec = ExerciseRecords()
        for entry in exercise.workoutEntries where entry.workout?.endedAt != nil {
            for set in entry.sets where counts(set) { rec.add(set) }
        }
        return rec
    }

    /// Finished workout entries for an exercise, newest first.
    public static func history(for exercise: Exercise) -> [WorkoutExercise] {
        exercise.workoutEntries
            .filter { $0.workout?.endedAt != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) > ($1.workout?.startedAt ?? .distantPast) }
    }

    /// "Previous" column: completed sets (in order) from the most recent finished workout containing `exercise`
    /// that started before `date`, skipping `excluding` (usually the active workout).
    public static func previousSets(for exercise: Exercise, before date: Date = .distantFuture,
                                    excluding: Workout? = nil) -> [SetEntry] {
        let entry = history(for: exercise).first { entry in
            guard let w = entry.workout else { return false }
            return w.startedAt < date && w.persistentModelID != excluding?.persistentModelID
        }
        return entry?.sortedSets.filter(\.isCompleted) ?? []
    }

    // MARK: Days, weeks, streaks

    public struct GymDay: Identifiable {
        /// Start of the calendar day.
        public let date: Date
        /// Workouts that day, earliest first.
        public let workouts: [Workout]
        public var id: Date { date }
        public var volume: Double { workouts.reduce(0) { $0 + Stats.volume($1) } }
        public var exerciseCount: Int { workouts.reduce(0) { $0 + $1.entries.count } }
        /// First start to last end.
        public var duration: TimeInterval {
            guard let first = workouts.first else { return 0 }
            let end = workouts.map { $0.endedAt ?? $0.startedAt }.max() ?? first.startedAt
            return end.timeIntervalSince(first.startedAt)
        }
    }

    /// Groups workouts by calendar day, newest day first.
    public static func gymDays(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> [GymDay] {
        Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.startedAt) }
            .map { GymDay(date: $0.key, workouts: $0.value.sorted { $0.startedAt < $1.startedAt }) }
            .sorted { $0.date > $1.date }
    }

    public struct WeekCount: Identifiable, Equatable {
        public let weekStart: Date
        public let workouts: Int
        public let gymDays: Int
        public var id: Date { weekStart }
    }

    /// The last `weeks` weeks (oldest first, current week last) with workout and gym-day counts.
    public static func perWeek(_ workouts: [Workout], weeks: Int = 8, now: Date = Date(),
                               calendar: Calendar = Stats.calendar) -> [WeekCount] {
        guard let current = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        var byWeek: [Date: [Workout]] = [:]
        for w in workouts {
            if let start = calendar.dateInterval(of: .weekOfYear, for: w.startedAt)?.start { byWeek[start, default: []].append(w) }
        }
        return (0..<weeks).reversed().compactMap { back in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: current) else { return nil }
            let list = byWeek[start] ?? []
            let days = Set(list.map { calendar.startOfDay(for: $0.startedAt) }).count
            return WeekCount(weekStart: start, workouts: list.count, gymDays: days)
        }
    }

    /// Consecutive weeks with at least `minimumGymDays` gym days, ending this week
    /// (or last week, if this week has not reached the minimum yet).
    public static func weekStreak(_ workouts: [Workout], minimumGymDays: Int = 1, now: Date = Date(),
                                  calendar: Calendar = Stats.calendar) -> Int {
        var daysPerWeek: [Date: Set<Date>] = [:]
        for w in workouts {
            if let start = calendar.dateInterval(of: .weekOfYear, for: w.startedAt)?.start {
                daysPerWeek[start, default: []].insert(calendar.startOfDay(for: w.startedAt))
            }
        }
        guard var week = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        func met(_ week: Date) -> Bool { (daysPerWeek[week]?.count ?? 0) >= minimumGymDays }
        if !met(week) { week = calendar.date(byAdding: .weekOfYear, value: -1, to: week)! }
        var streak = 0
        while met(week) {
            streak += 1
            week = calendar.date(byAdding: .weekOfYear, value: -1, to: week)!
        }
        return streak
    }
}

/// Running all-time bests for one exercise.
public struct ExerciseRecords: Equatable, Sendable {
    public var maxWeight: Double?
    public var bestOneRM: Double?
    public var maxVolume: Double?
    /// Most reps ever done at each exact weight.
    public var bestRepsByWeight: [Double: Int] = [:]
    public var totalVolume: Double = 0
    public var setCount: Int = 0

    public init() {}

    mutating func add(_ set: SetEntry) {
        let w = set.weight ?? 0, reps = set.reps ?? 0
        if w > 0 {
            maxWeight = max(maxWeight ?? 0, w)
            if let e = Stats.oneRepMax(weight: w, reps: reps) { bestOneRM = max(bestOneRM ?? 0, e) }
            maxVolume = max(maxVolume ?? 0, set.volume)
        }
        bestRepsByWeight[w] = max(bestRepsByWeight[w] ?? 0, reps)
        totalVolume += set.volume
        setCount += 1
    }
}
