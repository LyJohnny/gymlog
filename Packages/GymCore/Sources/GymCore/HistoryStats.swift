import Foundation
import SwiftData

/// Read-only queries for the History and Exercises screens.
public enum HistoryStats {
    /// One finished session of an exercise, for charts (oldest first).
    public struct SessionPoint: Identifiable, Equatable {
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
    public struct RepBest: Identifiable, Equatable {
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

    /// Persistent IDs of finished workouts whose name, or one of whose exercises' names, contains `query`.
    public static func workoutIDs(matching query: String, in context: ModelContext) -> Set<PersistentIdentifier> {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var ids = Set<PersistentIdentifier>()
        let byName = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil && $0.name.localizedStandardContains(q) })
        for w in (try? context.fetch(byName)) ?? [] { ids.insert(w.persistentModelID) }
        let exercises = FetchDescriptor<Exercise>(predicate: #Predicate { $0.name.localizedStandardContains(q) })
        for exercise in (try? context.fetch(exercises)) ?? [] {
            for entry in exercise.workoutEntries {
                if let w = entry.workout, w.endedAt != nil { ids.insert(w.persistentModelID) }
            }
        }
        return ids
    }
}
