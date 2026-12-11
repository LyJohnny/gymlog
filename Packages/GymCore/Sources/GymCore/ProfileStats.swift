import Foundation
import SwiftData

/// Lifetime totals for the Profile dashboard (finished workouts only).
public struct ProfileTotals: Equatable, Sendable {
    public var workouts = 0
    public var gymDays = 0
    public var volume: Double = 0
    public var duration: TimeInterval = 0
    public init() {}
}

/// How often an exercise was trained (one session = one workout containing it).
public struct ExerciseUsage: Identifiable, Equatable, Sendable {
    public let name: String
    public let sessions: Int
    public var id: String { name }
}

/// Working sets for one body part: this week vs the average of the previous weeks.
public struct BodyPartSets: Identifiable, Equatable, Sendable {
    public let bodyPart: BodyPart
    public let thisWeek: Int
    public let average: Double
    public var id: BodyPart { bodyPart }
}

extension Stats.WeekCount: @unchecked Sendable {}

/// Everything the Profile dashboard shows, computed in one pass off the main thread.
public struct ProfileDashboard: Sendable {
    public var weeks: [Stats.WeekCount] = []
    public var totals = ProfileTotals()
    public var weekStreak = 0
    public var gymDaysThisMonth = 0
    public var topExercises: [ExerciseUsage] = []
    public var muscles: [BodyPartSets] = []
    public var comparison = WeekComparison()
    public var longestStreak = 0
    public var totalSets = 0
    public var averageVisit: TimeInterval?
    public var usualStartHour: Int?
    public var bodyParts: [StatsRange: [BodyPartCount]] = [:]
    public var topBySets: [StatsRange: [TopExercise]] = [:]
    public var recentPRs: [RecentPR] = []
    /// Weighted working sets per diagram region this week (`MuscleCoverage.weekScores`).
    public var muscleScores: [MuscleRegion: Double] = [:]
    public init() {}
}

public enum ProfileStats {
    public static func totals(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> ProfileTotals {
        var t = ProfileTotals()
        var days = Set<Date>()
        for w in workouts where w.endedAt != nil {
            t.workouts += 1
            t.volume += Stats.volume(w)
            t.duration += w.duration()
            days.insert(calendar.startOfDay(for: w.startedAt))
        }
        t.gymDays = days.count
        return t
    }

    /// Most-trained exercises by number of finished workouts containing them; ties by name.
    public static func topExercises(_ workouts: [Workout], limit: Int = 5) -> [ExerciseUsage] {
        var counts: [String: Int] = [:]
        for w in workouts where w.endedAt != nil {
            for name in Set(w.entries.compactMap { $0.exercise?.name }) { counts[name, default: 0] += 1 }
        }
        return counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { ExerciseUsage(name: $0.key, sessions: $0.value) }
    }

    /// Distinct gym days in the calendar month containing `now`.
    public static func gymDaysInMonth(_ workouts: [Workout], now: Date = Date(), calendar: Calendar = Stats.calendar) -> Int {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return 0 }
        return Set(workouts.filter { $0.endedAt != nil && month.contains($0.startedAt) }
            .map { calendar.startOfDay(for: $0.startedAt) }).count
    }

    /// Counted sets (completed, non-warm-up) per body part in the current week vs the average of the `weeks` full
    /// weeks before it. Body parts with no sets in either are left out; sorted by this week, then average.
    public static func bodyPartSets(_ workouts: [Workout], weeks: Int = 4, now: Date = Date(),
                                    calendar: Calendar = Stats.calendar) -> [BodyPartSets] {
        guard let current = calendar.dateInterval(of: .weekOfYear, for: now),
              let earliest = calendar.date(byAdding: .weekOfYear, value: -weeks, to: current.start) else { return [] }
        var thisWeek: [BodyPart: Int] = [:]
        var before: [BodyPart: Int] = [:]
        for w in workouts where w.endedAt != nil && w.startedAt >= earliest && w.startedAt < current.end {
            let isCurrent = w.startedAt >= current.start
            for entry in w.entries {
                let n = entry.sets.filter(Stats.counts).count
                guard n > 0 else { continue }
                let part = entry.exercise?.bodyPart ?? .other
                if isCurrent { thisWeek[part, default: 0] += n } else { before[part, default: 0] += n }
            }
        }
        return Set(thisWeek.keys).union(before.keys)
            .map { BodyPartSets(bodyPart: $0, thisWeek: thisWeek[$0] ?? 0,
                                average: weeks > 0 ? Double(before[$0] ?? 0) / Double(weeks) : 0) }
            .sorted {
                if $0.thisWeek != $1.thisWeek { return $0.thisWeek > $1.thisWeek }
                if $0.average != $1.average { return $0.average > $1.average }
                return $0.bodyPart.displayName < $1.bodyPart.displayName
            }
    }

    public static func dashboard(_ workouts: [Workout], now: Date = Date(), calendar: Calendar = Stats.calendar,
                                 media: ExerciseMedia? = nil) -> ProfileDashboard {
        let finished = workouts.filter { $0.endedAt != nil }
        var d = ProfileDashboard()
        d.weeks = Stats.perWeek(finished, weeks: 12, now: now, calendar: calendar)
        d.totals = totals(finished, calendar: calendar)
        d.weekStreak = Stats.weekStreak(finished, now: now, calendar: calendar)
        d.gymDaysThisMonth = gymDaysInMonth(finished, now: now, calendar: calendar)
        d.topExercises = topExercises(finished)
        d.muscles = bodyPartSets(finished, now: now, calendar: calendar)
        d.comparison = weekComparison(finished, now: now, calendar: calendar)
        d.longestStreak = longestWeekStreak(finished, calendar: calendar)
        d.totalSets = finished.reduce(0) { $0 + $1.entries.reduce(0) { $0 + $1.sets.filter(Stats.counts).count } }
        d.averageVisit = averageVisit(finished, calendar: calendar)
        d.usualStartHour = usualStartHour(finished, calendar: calendar)
        for range in StatsRange.allCases {
            let start = range.start(now: now, calendar: calendar)
            d.bodyParts[range] = bodyPartCounts(finished, since: start)
            d.topBySets[range] = topExercisesBySets(finished, since: start, now: now)
        }
        d.recentPRs = recentPRs(finished)
        d.muscleScores = MuscleCoverage.weekScores(finished, muscles: { MuscleCoverage.muscles(for: $0, media: media) },
                                                   now: now, calendar: calendar)
        return d
    }

    /// Builds the dashboard on a background context so the main thread never walks 1,000+ workouts.
    public static func loadDashboard(container: ModelContainer, now: Date = Date(), calendar: Calendar = Stats.calendar,
                                     media: ExerciseMedia? = nil) async throws -> ProfileDashboard {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var fetch = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil })
            fetch.relationshipKeyPathsForPrefetching = [\.entries]
            return dashboard(try context.fetch(fetch), now: now, calendar: calendar, media: media)
        }.value
    }
}
