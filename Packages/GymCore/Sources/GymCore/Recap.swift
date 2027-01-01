import Foundation
import SwiftData

public enum RecapKind: String, CaseIterable, Sendable {
    case week, month, year

    fileprivate var component: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

/// One Monday-first week, calendar month or calendar year in the calendar's time zone.
public struct RecapPeriod: Hashable, Sendable {
    public let kind: RecapKind
    /// Start inclusive, end exclusive (local midnights).
    public let interval: DateInterval

    /// Weeks are Monday first and months Gregorian whatever calendar is passed in: only its time zone is used.
    fileprivate static func normalized(_ calendar: Calendar) -> Calendar {
        var c = Stats.calendar
        c.timeZone = calendar.timeZone
        return c
    }

    public static func containing(_ date: Date, kind: RecapKind, calendar: Calendar = Stats.calendar) -> RecapPeriod {
        RecapPeriod(kind: kind, interval: normalized(calendar).dateInterval(of: kind.component, for: date)!)
    }

    public func previous(calendar: Calendar = Stats.calendar) -> RecapPeriod {
        .containing(interval.start.addingTimeInterval(-1), kind: kind, calendar: calendar)
    }

    public func next(calendar: Calendar = Stats.calendar) -> RecapPeriod {
        .containing(interval.end, kind: kind, calendar: calendar)
    }

    public func isRunning(now: Date) -> Bool { contains(now) }

    /// `DateInterval.contains` also takes the end, which belongs to the next period.
    func contains(_ date: Date) -> Bool { date >= interval.start && date < interval.end }

    /// The spans behind `PeriodSummary.buckets`, oldest first: a week's 7 days, a month's weeks (cut at the month's
    /// ends), a year's 12 months.
    public func bucketIntervals(calendar: Calendar = Stats.calendar) -> [DateInterval] {
        let cal = Self.normalized(calendar)
        let unit: Calendar.Component = switch kind {
        case .week: .day
        case .month: .weekOfYear
        case .year: .month
        }
        var result: [DateInterval] = []
        var start = interval.start
        while start < interval.end, let end = cal.dateInterval(of: unit, for: start)?.end {
            result.append(DateInterval(start: start, end: min(end, interval.end)))
            start = end
        }
        return result
    }

    /// "This week", "Nov 23 – 29", "Nov 30 – Dec 6", "Nov 24 – 30, 2025" (not this year), "November 2026", "2026".
    public func title(now: Date, calendar: Calendar = Stats.calendar) -> String {
        let cal = Self.normalized(calendar)
        func text(_ date: Date, _ format: String) -> String { RecapStats.format(date, format, cal) }
        switch kind {
        case .month: return text(interval.start, "MMMM yyyy")
        case .year: return text(interval.start, "yyyy")
        case .week:
            if isRunning(now: now) { return "This week" }
            let first = interval.start, last = interval.end.addingTimeInterval(-1)
            if !cal.isDate(first, equalTo: last, toGranularity: .year) {
                return "\(text(first, "MMM d, yyyy")) – \(text(last, "MMM d, yyyy"))"
            }
            let sameMonth = cal.isDate(first, equalTo: last, toGranularity: .month)
            let year = cal.isDate(first, equalTo: now, toGranularity: .year) ? "" : ", \(text(first, "yyyy"))"
            return "\(text(first, "MMM d")) – \(text(last, sameMonth ? "d" : "MMM d"))\(year)"
        }
    }
}

/// A set as it was done.
public struct LiftSet: Equatable, Sendable {
    public let weight: Double
    public let reps: Int
}

/// The heaviest weight used in one session of a lift.
public struct LiftPoint: Identifiable, Equatable, Sendable {
    public let date: Date
    public let weight: Double
    public var id: Date { date }
}

/// An exercise that went up within a period, told in real sets: a heavier weight, or more reps at the same weight.
public struct LiftChange: Identifiable, Equatable, Sendable {
    public let name: String
    /// The best set (heaviest, then most reps) of the first and of the last fifth of its sessions. When that last fifth is
    /// 3 sessions or more, only weights used in at least 2 of them count for `to`: one heavy day is not a gain yet.
    public let from: LiftSet
    public let to: LiftSet
    /// One per session, oldest first.
    public let points: [LiftPoint]
    /// Sessions with a weighted set.
    public var sessions: Int { points.count }
    /// How much heavier: 12.5 = 12.5%; 0 when only the reps went up.
    public var percent: Double { (to.weight / from.weight - 1) * 100 }
    public var id: String { name }
}

public struct PeriodSummary: Equatable, Sendable {
    public let period: RecapPeriod
    public var totals = PeriodTotals()
    public var reps = 0
    /// Sum of `RecapStats.cappedDuration`.
    public var activeTime: TimeInterval = 0
    /// Local midnights, oldest first.
    public var trainedDays: [Date] = []
    /// One per `period.bucketIntervals()`.
    public var buckets: [PeriodTotals] = []
    public var topExercises: [TopExercise] = []
    /// Most sets first; the main body parts are always listed, also with 0.
    public var bodyParts: [BodyPartCount] = []
    /// Empty unless `muscles` was given.
    public var muscleScores: [MuscleRegion: Double] = [:]
    /// Newest first; `kinds` holds only "1RM" and "Weight".
    public var records: [RecentPR] = []
    /// Biggest first; always empty for a week.
    public var gains: [LiftChange] = []
    /// The weekday with the most gym days, 1 = Sunday ... 7 = Saturday (as `Calendar`); ties go to the one nearer Monday.
    public var busiestWeekday: Int?
    /// 0-23, on the clock of `usualStartZone`.
    public var usualStartHour: Int?
    public var usualStartZone: TimeZone?
    /// Most weeks in a row with a gym day.
    public var longestWeekRun = 0
    /// Most days off in a row between two gym days of the period (time before the first and after the last is not a break).
    public var longestBreakDays = 0
    public var isEmpty: Bool { totals.workouts == 0 }
}

public struct Recap: Equatable, Sendable {
    public let current: PeriodSummary
    /// What to compare with. For a running period only the part of the previous one up to the same point (Tuesday noon
    /// vs last Tuesday noon). nil when either side has no workouts: there is nothing fair to compare.
    public let previous: PeriodSummary?
    /// The period holding `lastWorkout` (this one unless it is empty).
    public let lastActive: RecapPeriod?
    /// Start of the newest finished workout before the period's end.
    public let lastWorkout: Date?
}

/// Weekly, monthly and yearly recaps. Worked out on demand from finished workouts, nothing is stored.
public enum RecapStats {
    /// A workout left open for hours counts at most this long per ticked set.
    static let maxSecondsPerSet: TimeInterval = 600

    /// Sessions an exercise needs before a gain is shown. Year: a fifth is then at least 2 sessions, so one odd day does
    /// not decide it. Month: about once a week, comparing the first session with the last.
    static func minimumSessions(_ kind: RecapKind) -> Int? {
        switch kind {
        case .week: nil
        case .month: 4
        case .year: 10
        }
    }

    /// Everything about one period. `workouts` may hold more than the period; unfinished and other ones are skipped.
    public static func summary(_ workouts: [Workout], period: RecapPeriod, calendar: Calendar = Stats.calendar,
                               muscles: ((Exercise) -> ExerciseMuscles?)? = nil) -> PeriodSummary {
        summary(workouts, period: period, until: period.interval.end, calendar: calendar, muscles: muscles)
    }

    private static func summary(_ workouts: [Workout], period: RecapPeriod, until end: Date, calendar: Calendar,
                                muscles: ((Exercise) -> ExerciseMuscles?)?) -> PeriodSummary {
        let cal = RecapPeriod.normalized(calendar)
        let list = workouts
            .filter { $0.endedAt != nil && period.contains($0.startedAt) && $0.startedAt < end }
            .sorted { $0.startedAt < $1.startedAt }
        var s = PeriodSummary(period: period)
        s.totals = ProfileStats.periodTotals(list, in: period.interval, calendar: cal)
        s.buckets = period.bucketIntervals(calendar: cal).map { ProfileStats.periodTotals(list, in: $0, calendar: cal) }
        s.bodyParts = ProfileStats.bodyPartCounts(list, since: nil)
        guard !list.isEmpty else { return s }

        for w in list {
            for entry in w.entries { s.reps += entry.sets.filter(Stats.counts).reduce(0) { $0 + ($1.reps ?? 0) } }
            s.activeTime += cappedDuration(w)
            if let muscles { MuscleCoverage.addScores(of: w, into: &s.muscleScores, muscles: muscles) }
        }
        s.trainedDays = Set(list.map { cal.startOfDay(for: $0.startedAt) }).sorted()
        s.topExercises = ProfileStats.topExercisesBySets(list, since: period.interval.start, now: end)
        s.records = records(list)
        s.gains = gains(list, kind: period.kind)
        s.busiestWeekday = busiestWeekday(s.trainedDays, calendar: cal)
        s.usualStartHour = ProfileStats.usualStartHour(list, calendar: cal)
        s.usualStartZone = ProfileStats.usualStartZone(list, calendar: cal)
        s.longestWeekRun = ProfileStats.longestWeekStreak(list, calendar: cal)
        s.longestBreakDays = zip(s.trainedDays, s.trainedDays.dropFirst())
            .map { (cal.dateComponents([.day], from: $0, to: $1).day ?? 1) - 1 }.max() ?? 0
        return s
    }

    public static func recap(_ workouts: [Workout], period: RecapPeriod, now: Date = Date(), calendar: Calendar = Stats.calendar,
                             muscles: ((Exercise) -> ExerciseMuscles?)? = nil) -> Recap {
        let current = summary(workouts, period: period, calendar: calendar, muscles: muscles)
        let before = period.previous(calendar: calendar)
        let end = period.isRunning(now: now) ? samePoint(as: now, of: period, in: before, calendar: calendar) : before.interval.end
        var previous: PeriodSummary?
        if !current.isEmpty {
            let p = summary(workouts, period: before, until: end, calendar: calendar, muscles: muscles)
            if !p.isEmpty { previous = p }
        }
        let last = workouts.filter { $0.endedAt != nil && $0.startedAt < period.interval.end }.map(\.startedAt).max()
        return Recap(current: current, previous: previous,
                     lastActive: last.map { .containing($0, kind: period.kind, calendar: calendar) }, lastWorkout: last)
    }

    /// As far into `before` as `now` is into `period`, by the calendar (Mar 31 in a running March = all of February).
    private static func samePoint(as now: Date, of period: RecapPeriod, in before: RecapPeriod, calendar: Calendar) -> Date {
        let cal = RecapPeriod.normalized(calendar)
        let into = cal.dateComponents([.month, .day, .hour, .minute, .second], from: period.interval.start, to: now)
        return min(cal.date(byAdding: into, to: before.interval.start) ?? before.interval.end, before.interval.end)
    }

    /// Off the main thread, reading only the workouts of this period and the one before. Works on a private copy of the
    /// store file (`BackupExport.withCopy`): exercises and sets are loaded only when read, and one deleted in between
    /// would crash. Unsaved edits are not seen.
    public static func load(container: ModelContainer, period: RecapPeriod, now: Date = Date(), calendar: Calendar = Stats.calendar,
                            muscles: (@Sendable (Exercise) -> ExerciseMuscles?)? = nil) async throws -> Recap {
        try await Task.detached(priority: .userInitiated) {
            try BackupExport.withCopy(of: container) { context in
                let start = period.previous(calendar: calendar).interval.start, end = period.interval.end
                var fetch = FetchDescriptor<Workout>(predicate: #Predicate {
                    $0.endedAt != nil && $0.startedAt >= start && $0.startedAt < end
                })
                fetch.relationshipKeyPathsForPrefetching = [\.entries]
                var workouts = try context.fetch(fetch)
                if workouts.isEmpty {
                    var newest = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil && $0.startedAt < start },
                                                          sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
                    newest.fetchLimit = 1
                    workouts = try context.fetch(newest)
                }
                return recap(workouts, period: period, now: now, calendar: calendar, muscles: muscles)
            }
        }.value
    }

    /// Time trained (pauses left out), at most 10 minutes per ticked set: a workout nobody finished for hours is not hours
    /// of training.
    public static func cappedDuration(_ workout: Workout) -> TimeInterval {
        let ticked = workout.entries.reduce(0) { $0 + $1.sets.filter(\.isCompleted).count }
        return min(WorkoutPause.activeTime(of: [workout]), Double(ticked) * maxSecondsPerSet)
    }

    /// "2 gym days this week", "6 gym days in November 2026", "2 gym days, Nov 23 – 29",
    /// "No workouts this week. Last workout: Dec 11."
    public static func headline(_ recap: Recap, now: Date = Date(), calendar: Calendar = Stats.calendar) -> String {
        let period = recap.current.period
        let running = period.isRunning(now: now)
        let title = period.title(now: now, calendar: calendar)
        let when = running ? " this \(period.kind.rawValue)" : period.kind == .week ? ", \(title)" : " in \(title)"
        if !recap.current.isEmpty {
            let days = recap.current.totals.gymDays
            return "\(days) gym day\(days == 1 ? "" : "s")\(when)"
        }
        guard let last = recap.lastWorkout else { return running ? "No workouts yet." : "No workouts\(when)." }
        let cal = RecapPeriod.normalized(calendar)
        let date = format(last, cal.isDate(last, equalTo: now, toGranularity: .year) ? "MMM d" : "MMM d, yyyy", cal)
        // Browsing back: there may well be newer ones.
        return "No workouts\(when). Last workout\(period.interval.end <= now ? " before that" : ""): \(date)."
    }

    // MARK: Parts

    /// Sets that were the heaviest weight or the best est. 1RM so far, one row per exercise and workout, newest first.
    /// An exercise's first session is only the starting point, not a record.
    private static func records(_ workouts: [Workout]) -> [RecentPR] {
        var firstSession: [PersistentIdentifier: Date] = [:]
        var result: [RecentPR] = []
        for w in workouts.reversed() {
            var order: [Exercise] = []
            var sets: [PersistentIdentifier: [SetEntry]] = [:]
            for entry in w.sortedEntries {
                let best = entry.sets.filter { ($0.isWeightPR || $0.isOneRMPR) && Stats.counts($0) }
                guard !best.isEmpty, let exercise = entry.exercise else { continue }
                if sets[exercise.persistentModelID] == nil { order.append(exercise) }
                sets[exercise.persistentModelID, default: []] += best
            }
            for exercise in order {
                let id = exercise.persistentModelID, prs = sets[id] ?? []
                let first = firstSession[id] ?? start(ofFirstSessionOf: exercise)
                firstSession[id] = first
                guard w.startedAt > first else { continue }
                let best = Stats.bestSet(prs)
                var kinds: [String] = []
                if prs.contains(where: \.isOneRMPR) { kinds.append("1RM") }
                if prs.contains(where: \.isWeightPR) { kinds.append("Weight") }
                result.append(RecentPR(exerciseName: exercise.name, date: w.startedAt, weight: best?.weight, reps: best?.reps, kinds: kinds))
            }
        }
        return result
    }

    /// From the exercise itself, so it is right even when only one period's workouts were fetched.
    private static func start(ofFirstSessionOf exercise: Exercise) -> Date {
        // Dates read once each: sorting model objects by date (`Stats.history`) took half of a year's recap.
        exercise.workoutEntries
            .compactMap { entry in entry.workout.flatMap { $0.endedAt == nil ? nil : (start: $0.startedAt, entry: entry) } }
            .sorted { $0.start < $1.start }
            .first { $0.entry.sets.contains(where: Stats.counts) }?.start ?? .distantPast
    }

    /// Exercises whose best set got heavier, or kept its weight with more reps. Assisted ones are left out: their weight
    /// is help, not load. Sets without weight are skipped.
    private static func gains(_ workouts: [Workout], kind: RecapKind) -> [LiftChange] {
        guard let minimum = minimumSessions(kind) else { return [] }
        func isBetter(_ a: LiftSet, than b: LiftSet) -> Bool { (a.weight, a.reps) > (b.weight, b.reps) }
        func best(_ sets: [LiftSet]) -> LiftSet? { sets.max { isBetter($1, than: $0) } }
        var sessions: [String: [(date: Date, sets: [LiftSet])]] = [:]
        for w in workouts {
            var done: [String: [LiftSet]] = [:]
            for entry in w.entries {
                guard let exercise = entry.exercise, exercise.category != .assistedBodyweight else { continue }
                for set in entry.sets where Stats.counts(set) {
                    guard let weight = set.weight, weight > 0, let reps = set.reps else { continue }
                    done[exercise.name, default: []].append(LiftSet(weight: weight, reps: reps))
                }
            }
            for (name, sets) in done { sessions[name, default: []].append((w.startedAt, sets)) }
        }
        return sessions.compactMap { name, list -> LiftChange? in
            guard list.count >= minimum else { return nil }
            let fifth = max(1, list.count / 5)
            let last = list.suffix(fifth).map(\.sets)
            var candidates = last.flatMap { $0 }
            if fifth >= 3 {
                candidates.removeAll { set in last.filter { $0.contains { $0.weight == set.weight } }.count < 2 }
            }
            guard let from = best(list.prefix(fifth).flatMap(\.sets)), let to = best(candidates), isBetter(to, than: from) else { return nil }
            let points = list.map { LiftPoint(date: $0.date, weight: $0.sets.map(\.weight).max() ?? 0) }
            return LiftChange(name: name, from: from, to: to, points: points)
        }
        .sorted { a, b in
            // By pounds: percent would put a 5 lb step on a light lift first.
            let (pa, pb) = (a.to.weight - a.from.weight, b.to.weight - b.from.weight)
            if pa != pb { return pa > pb }
            if a.percent != b.percent { return a.percent > b.percent }
            let (ra, rb) = (a.to.reps - a.from.reps, b.to.reps - b.from.reps)
            return ra != rb ? ra > rb : a.name < b.name
        }
    }

    private static func busiestWeekday(_ days: [Date], calendar: Calendar) -> Int? {
        var counts: [Int: Int] = [:]
        for day in days { counts[calendar.component(.weekday, from: day), default: 0] += 1 }
        func fromMonday(_ weekday: Int) -> Int { (weekday + 5) % 7 }
        return counts.max { a, b in a.value != b.value ? a.value < b.value : fromMonday(a.key) > fromMonday(b.key) }?.key
    }

    fileprivate static func format(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = format
        return f.string(from: date)
    }
}
