import Foundation
import SwiftData

/// History "Weeks" view: one summary per Monday-first week.
public struct WeekSummary: Identifiable, Equatable, Sendable {
    public let weekStart: Date
    public var totals = PeriodTotals()
    /// Mon...Sun: trained that day.
    public var trainedDays = [Bool](repeating: false, count: 7)
    /// Weighted working sets per muscle (as Profile's "This week so far"); empty unless `summaries` got `muscles`.
    public var muscleScores: [MuscleRegion: Double] = [:]
    public var id: Date { weekStart }
}

public enum HistoryWeeks {
    /// Every week from the first finished workout's week through the week of `now`, newest first; weeks without
    /// workouts are included (all zeros) so gaps show.
    public static func summaries(_ workouts: [Workout], now: Date = Date(), calendar: Calendar = Stats.calendar,
                                 muscles: ((Exercise) -> ExerciseMuscles?)? = nil) -> [WeekSummary] {
        let finished = workouts.filter { $0.endedAt != nil }
        guard let first = finished.map(\.startedAt).min(),
              var week = calendar.dateInterval(of: .weekOfYear, for: first)?.start,
              let current = calendar.dateInterval(of: .weekOfYear, for: max(now, first))?.start else { return [] }
        var byWeek: [Date: WeekSummary] = [:]
        var days: [Date: Set<Date>] = [:]
        for w in finished {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: w.startedAt)?.start else { continue }
            var s = byWeek[start] ?? WeekSummary(weekStart: start)
            s.totals.workouts += 1
            for entry in w.entries {
                let counted = entry.sets.filter(Stats.counts)
                s.totals.sets += counted.count
                s.totals.volume += counted.reduce(0) { $0 + $1.volume }
            }
            if let muscles { MuscleCoverage.addScores(of: w, into: &s.muscleScores, muscles: muscles) }
            let day = calendar.startOfDay(for: w.startedAt)
            days[start, default: []].insert(day)
            // Monday-first index: weekday 2 (Mon) -> 0 ... 1 (Sun) -> 6.
            s.trainedDays[(calendar.component(.weekday, from: day) + 5) % 7] = true
            byWeek[start] = s
        }
        var result: [WeekSummary] = []
        while week <= current {
            var s = byWeek[week] ?? WeekSummary(weekStart: week)
            s.totals.gymDays = days[week]?.count ?? 0
            result.append(s)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return result.reversed()
    }

    /// Same, on a background context (5,800+ sets must not be walked on the main thread).
    public static func load(container: ModelContainer, now: Date = Date(), calendar: Calendar = Stats.calendar,
                            muscles: (@Sendable (Exercise) -> ExerciseMuscles?)? = nil) async throws -> [WeekSummary] {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var fetch = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil })
            fetch.relationshipKeyPathsForPrefetching = [\.entries]
            return summaries(try context.fetch(fetch), now: now, calendar: calendar, muscles: muscles)
        }.value
    }

    /// "Tue, Nov 24" header line: "4 workouts · 16 sets · 52 min" (counted sets; time = sum of workout durations,
    /// paused time and the walks between machines left out).
    public static func daySummary(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> (workouts: Int, sets: Int, duration: TimeInterval) {
        let finished = workouts.filter { $0.endedAt != nil }
        let sets = finished.reduce(0) { $0 + $1.entries.reduce(0) { $0 + $1.sets.filter(Stats.counts).count } }
        return (finished.count, sets, WorkoutPause.activeTime(of: finished))
    }
}
