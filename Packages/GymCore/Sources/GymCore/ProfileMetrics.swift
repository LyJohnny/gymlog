import Foundation

/// Gym days, workouts, counted sets and volume over some span (a week, a range).
public struct PeriodTotals: Equatable, Sendable {
    public var gymDays = 0
    public var workouts = 0
    public var sets = 0
    public var volume: Double = 0
    public init(gymDays: Int = 0, workouts: Int = 0, sets: Int = 0, volume: Double = 0) {
        self.gymDays = gymDays; self.workouts = workouts; self.sets = sets; self.volume = volume
    }
}

/// This calendar week so far vs all of last week.
public struct WeekComparison: Equatable, Sendable {
    public var thisWeek = PeriodTotals()
    public var lastWeek = PeriodTotals()
    public init() {}
}

/// Profile time-range control.
public enum StatsRange: String, CaseIterable, Identifiable, Sendable {
    case weeks4 = "4 weeks", months3 = "3 months", year = "1 year", all = "All"
    public var id: String { rawValue }
    public var short: String {
        switch self {
        case .weeks4: "4W"
        case .months3: "3M"
        case .year: "1Y"
        case .all: "All"
        }
    }

    /// Start of the range (local midnight); nil = all time. 4 weeks = today and the 27 days before it.
    public func start(now: Date, calendar: Calendar = Stats.calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .weeks4: return calendar.date(byAdding: .day, value: -27, to: today)
        case .months3: return calendar.date(byAdding: .month, value: -3, to: today)
        case .year: return calendar.date(byAdding: .year, value: -1, to: today)
        case .all: return nil
        }
    }
}

public struct BodyPartCount: Identifiable, Equatable, Sendable {
    public let bodyPart: BodyPart
    public let sets: Int
    public var id: BodyPart { bodyPart }
}

public enum Trend: String, Equatable, Sendable { case up, down, flat }

/// An exercise ranked by counted sets in a range, with its best est. 1RM there and which way that is going.
public struct TopExercise: Identifiable, Equatable, Sendable {
    public let name: String
    public let sets: Int
    public let sessions: Int
    public let bestOneRM: Double?
    /// Best est. 1RM in the later half of the range vs the earlier half (±1% = flat); nil without both halves.
    public let trend: Trend?
    public var id: String { name }
}

/// One exercise session with at least one PR set: its best PR set and every PR kind it hit.
public struct RecentPR: Identifiable, Equatable, Sendable {
    public let exerciseName: String
    public let date: Date
    public let weight: Double?
    public let reps: Int?
    /// "1RM", "Weight", "Volume", "Reps" in that order.
    public let kinds: [String]
    public var id: String { "\(exerciseName)|\(date.timeIntervalSince1970)" }
}

extension ProfileStats {
    /// Totals for finished workouts that started in `interval`.
    public static func periodTotals(_ workouts: [Workout], in interval: DateInterval,
                                    calendar: Calendar = Stats.calendar) -> PeriodTotals {
        var t = PeriodTotals()
        var days = Set<Date>()
        for w in workouts where w.endedAt != nil && w.startedAt >= interval.start && w.startedAt < interval.end {
            t.workouts += 1
            days.insert(calendar.startOfDay(for: w.startedAt))
            for entry in w.entries {
                let counted = entry.sets.filter(Stats.counts)
                t.sets += counted.count
                t.volume += counted.reduce(0) { $0 + $1.volume }
            }
        }
        t.gymDays = days.count
        return t
    }

    public static func weekComparison(_ workouts: [Workout], now: Date = Date(),
                                      calendar: Calendar = Stats.calendar) -> WeekComparison {
        var c = WeekComparison()
        guard let current = calendar.dateInterval(of: .weekOfYear, for: now),
              let lastStart = calendar.date(byAdding: .weekOfYear, value: -1, to: current.start) else { return c }
        c.thisWeek = periodTotals(workouts, in: current, calendar: calendar)
        c.lastWeek = periodTotals(workouts, in: DateInterval(start: lastStart, end: current.start), calendar: calendar)
        return c
    }

    /// Most consecutive weeks (Monday first) with at least one gym day, ever.
    public static func longestWeekStreak(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> Int {
        let weeks = Set(workouts.filter { $0.endedAt != nil }
            .compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.startedAt)?.start }).sorted()
        var best = 0, run = 0
        var previous: Date?
        for week in weeks {
            if let p = previous, calendar.date(byAdding: .weekOfYear, value: 1, to: p) == week { run += 1 } else { run = 1 }
            best = max(best, run)
            previous = week
        }
        return best
    }

    /// Mean visit length, door to door: first start to last end of the workouts that started and ended on the same
    /// calendar day. A workout paused and finished on a later day is left out, so it can't stretch a visit to days.
    /// nil without such days.
    public static func averageVisit(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> TimeInterval? {
        let sameDay = workouts.filter { w in w.endedAt.map { calendar.isDate($0, inSameDayAs: w.startedAt) } ?? false }
        let days = Stats.gymDays(sameDay, calendar: calendar)
        guard !days.isEmpty else { return nil }
        return days.reduce(0) { $0 + $1.duration } / Double(days.count)
    }

    /// The hour (0-23) the first workout of a gym day most often starts in, on the clock where it was done (a 5 PM
    /// workout stays 5 PM after flying to another zone); ties go to the earlier hour.
    public static func usualStartHour(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> Int? {
        var counts: [Int: Int] = [:]
        for day in Stats.gymDays(workouts.filter { $0.endedAt != nil }, calendar: calendar) {
            guard let first = day.workouts.first else { continue }
            var local = calendar
            local.timeZone = first.timeZone
            counts[local.component(.hour, from: first.startedAt), default: 0] += 1
        }
        return counts.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key
    }

    /// The zone most gym days' first workout was done in, to label `usualStartHour` ("5-6 PM ET"); ties go to the
    /// zone of the most recent day.
    public static func usualStartZone(_ workouts: [Workout], calendar: Calendar = Stats.calendar) -> TimeZone? {
        var counts: [String: (n: Int, last: Date)] = [:]
        for day in Stats.gymDays(workouts.filter { $0.endedAt != nil }, calendar: calendar) {
            guard let first = day.workouts.first else { continue }
            let id = first.timeZone.identifier, old = counts[id]
            counts[id] = ((old?.n ?? 0) + 1, max(old?.last ?? .distantPast, first.startedAt))
        }
        return counts.max { a, b in a.value.n != b.value.n ? a.value.n < b.value.n : a.value.last < b.value.last }
            .flatMap { TimeZone(identifier: $0.key) }
    }

    /// "ET", "PT" (the zone's short generic name; "GMT+1" style where a region has none).
    public static func zoneLabel(_ zone: TimeZone, locale: Locale = Locale(identifier: "en_US")) -> String {
        zone.localizedName(for: .shortGeneric, locale: locale) ?? zone.abbreviation() ?? zone.identifier
    }

    /// Body parts every program trains: always listed (0 shows what is being skipped).
    public static let mainBodyParts: [BodyPart] = [.chest, .back, .shoulders, .arms, .legs, .core]

    /// Counted sets per body part for workouts started on or after `start` (nil = all). Main body parts always appear;
    /// others only with sets. Most sets first, ties by name.
    public static func bodyPartCounts(_ workouts: [Workout], since start: Date?) -> [BodyPartCount] {
        var counts = Dictionary(uniqueKeysWithValues: mainBodyParts.map { ($0, 0) })
        for w in workouts where w.endedAt != nil && w.startedAt >= (start ?? .distantPast) {
            for entry in w.entries {
                let n = entry.sets.filter(Stats.counts).count
                if n > 0 { counts[entry.exercise?.bodyPart ?? .other, default: 0] += n }
            }
        }
        return counts.map { BodyPartCount(bodyPart: $0.key, sets: $0.value) }
            .sorted { $0.sets != $1.sets ? $0.sets > $1.sets : $0.bodyPart.displayName < $1.bodyPart.displayName }
    }

    /// Exercises with the most counted sets since `start` (nil = all), with best est. 1RM (Brzycki, warm-ups out,
    /// over 12 reps ignored) and its trend: the later half of the span vs the earlier half.
    public static func topExercisesBySets(_ workouts: [Workout], since start: Date?, now: Date = Date(),
                                          limit: Int = 5) -> [TopExercise] {
        let inRange = workouts.filter { $0.endedAt != nil && $0.startedAt >= (start ?? .distantPast) && $0.startedAt <= now }
        guard let first = inRange.map(\.startedAt).min() else { return [] }
        let spanStart = start ?? first
        let middle = spanStart.addingTimeInterval(now.timeIntervalSince(spanStart) / 2)
        struct Acc { var sets = 0; var sessions = 0; var best: Double?; var early: Double?; var late: Double? }
        var acc: [String: Acc] = [:]
        for w in inRange {
            var seen = Set<String>()
            for entry in w.entries {
                guard let name = entry.exercise?.name else { continue }
                let counted = entry.sets.filter(Stats.counts)
                guard !counted.isEmpty else { continue }
                var a = acc[name] ?? Acc()
                a.sets += counted.count
                if seen.insert(name).inserted { a.sessions += 1 }
                let e1 = counted.compactMap { s in (s.weight ?? 0) > 0 ? Stats.oneRepMax(weight: s.weight!, reps: s.reps ?? 0) : nil }.max()
                if let e1 {
                    a.best = max(a.best ?? 0, e1)
                    if w.startedAt < middle { a.early = max(a.early ?? 0, e1) } else { a.late = max(a.late ?? 0, e1) }
                }
                acc[name] = a
            }
        }
        return acc.sorted { $0.value.sets != $1.value.sets ? $0.value.sets > $1.value.sets : $0.key < $1.key }
            .prefix(limit)
            .map { name, a in
                var trend: Trend?
                if let e = a.early, let l = a.late, e > 0 {
                    trend = l > e * 1.01 ? .up : l < e * 0.99 ? .down : .flat
                }
                return TopExercise(name: name, sets: a.sets, sessions: a.sessions, bestOneRM: a.best, trend: trend)
            }
    }

    /// The newest `limit` exercise sessions that set a PR, newest first.
    public static func recentPRs(_ workouts: [Workout], limit: Int = 5) -> [RecentPR] {
        var result: [RecentPR] = []
        for w in workouts.filter({ $0.endedAt != nil }).sorted(by: { $0.startedAt > $1.startedAt }) {
            for entry in w.sortedEntries {
                let prs = Stats.recordSets(entry).filter(Stats.counts) // none on an exercise's first session
                guard !prs.isEmpty, let name = entry.exercise?.name else { continue }
                let best = Stats.bestSet(prs)
                var kinds: [String] = []
                if prs.contains(where: \.isOneRMPR) { kinds.append("1RM") }
                if prs.contains(where: \.isWeightPR) { kinds.append("Weight") }
                if prs.contains(where: \.isVolumePR) { kinds.append("Volume") }
                if prs.contains(where: \.isRepPR) { kinds.append("Reps") }
                result.append(RecentPR(exerciseName: name, date: w.startedAt, weight: best?.weight, reps: best?.reps, kinds: kinds))
                if result.count == limit { return result }
            }
        }
        return result
    }
}
