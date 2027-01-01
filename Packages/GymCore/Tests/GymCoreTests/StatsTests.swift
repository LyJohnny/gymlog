import Foundation
import SwiftData
import Testing
@testable import GymCore

private var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2
    c.timeZone = newYork
    return c
}

private func date(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

/// Inserts a finished one-exercise workout with sets given as (weight, reps).
@discardableResult
private func workout(_ ctx: ModelContext, _ exercise: Exercise, _ start: String, _ sets: [(Double, Int)],
                     types: [SetType]? = nil) -> Workout {
    let w = Workout(name: exercise.name, startedAt: date(start), endedAt: date(start).addingTimeInterval(600))
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: exercise)
    w.entries.append(e)
    for (i, s) in sets.enumerated() {
        e.sets.append(SetEntry(order: i, type: types?[i] ?? .normal, weight: s.0, reps: s.1, completedAt: w.startedAt))
    }
    return w
}

@Suite struct StatsTests {
    @Test func brzyckiOneRepMax() {
        #expect(Stats.oneRepMax(weight: 100, reps: 1) == 100)
        #expect(Stats.oneRepMax(weight: 100, reps: 10)! == 100.0 * 36 / 27)
        #expect(Stats.oneRepMax(weight: 100, reps: 12)! == 100.0 * 36 / 25)
        #expect(Stats.oneRepMax(weight: 100, reps: 13) == nil)
        #expect(Stats.oneRepMax(weight: 100, reps: 0) == nil)
    }

    @Test func volumeSkipsWarmupsAndUnfinished() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        let w = workout(ctx, ex, "2026-01-01 10:00:00", [(50, 10), (90, 8), (90, 6)], types: [.warmup, .normal, .drop])
        w.entries[0].sets.append(SetEntry(order: 3, weight: 100, reps: 5)) // not completed
        #expect(Stats.volume(w) == 90 * 8 + 90 * 6)
        #expect(Stats.bestSet(w.entries[0].sets)?.reps == 8)
    }

    @Test func prPassFlagsOnlyStrictImprovements() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        let a = workout(ctx, ex, "2026-01-01 10:00:00", [(80, 8), (80, 7), (90, 5)])
        let b = workout(ctx, ex, "2026-01-03 10:00:00", [(80, 8), (80, 9), (85, 5)])
        let warm = workout(ctx, ex, "2026-01-05 10:00:00", [(200, 1)], types: [.warmup])
        try ctx.save()
        try Stats.recomputePRs(in: ctx)

        let sa = a.sortedEntries[0].sortedSets, sb = b.sortedEntries[0].sortedSets
        #expect(sa[0].isWeightPR && sa[0].isOneRMPR && sa[0].isVolumePR && sa[0].isRepPR) // first ever set
        #expect(!sa[1].isPR)                                   // 80x7 beats nothing
        #expect(sa[2].isWeightPR && sa[2].isRepPR && !sa[2].isVolumePR) // 90x5: weight PR, 1st at 90, vol 450 < 640
        #expect(sa[2].isOneRMPR == (Stats.oneRepMax(weight: 90, reps: 5)! > Stats.oneRepMax(weight: 80, reps: 8)!))
        #expect(!sb[0].isPR)                                   // ties are not PRs
        #expect(sb[1].isRepPR && sb[1].isVolumePR && sb[1].isOneRMPR && !sb[1].isWeightPR)
        #expect(sb[2].isRepPR && !sb[2].isWeightPR)            // first time at 85
        #expect(!warm.sortedEntries[0].sortedSets[0].isPR)     // warm-ups never count
        #expect(Stats.prCount(b) == 2)

        let rec = Stats.records(for: ex)
        #expect(rec.maxWeight == 90 && rec.maxVolume == 720 && rec.bestRepsByWeight[80] == 9)
        #expect(rec.bestOneRM == Stats.oneRepMax(weight: 80, reps: 9))
    }

    @Test func previousSetsLookup() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Lat Pulldown (Cable)", category: .cable, bodyPart: .back)
        let other = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        ctx.insert(ex); ctx.insert(other)
        workout(ctx, ex, "2026-01-01 10:00:00", [(70, 12)])
        workout(ctx, ex, "2026-01-08 10:00:00", [(80, 10), (80, 9)])
        workout(ctx, other, "2026-01-09 10:00:00", [(200, 10)])
        let active = Workout(name: "Lat", startedAt: date("2026-01-10 10:00:00"))
        ctx.insert(active)
        let entry = WorkoutExercise(order: 0, exercise: ex)
        active.entries.append(entry)
        entry.sets.append(SetEntry(order: 0, weight: 999, reps: 1, completedAt: Date()))
        try ctx.save()

        let prev = Stats.previousSets(for: ex, excluding: active)
        #expect(prev.map(\.weight) == [80, 80] && prev.map(\.reps) == [10, 9])
        #expect(Stats.previousSets(for: ex, before: date("2026-01-08 10:00:00")).map(\.weight) == [70])
        #expect(Stats.previousSets(for: other, before: date("2026-01-01 00:00:00")).isEmpty)
    }

    @Test func gymDaysWeeksAndStreak() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        ctx.insert(ex)
        // Mon Dec 7 2026 (two workouts), Wed Dec 2, Mon Nov 23 (gap week Nov 30 has Dec 2 -> fine), none week of Nov 16.
        let ws = [
            workout(ctx, ex, "2026-12-07 18:00:00", [(100, 10)]),
            workout(ctx, ex, "2026-12-07 18:15:00", [(100, 10)]),
            workout(ctx, ex, "2026-12-02 18:00:00", [(100, 10)]),
            workout(ctx, ex, "2026-11-23 18:00:00", [(100, 10)]),
            workout(ctx, ex, "2026-11-09 18:00:00", [(100, 10)]),
        ]
        let days = Stats.gymDays(ws, calendar: cal)
        #expect(days.count == 4)
        #expect(days[0].workouts.count == 2 && days[0].exerciseCount == 2)
        #expect(days[0].duration == 25 * 60)
        #expect(days[0].volume == 2000)

        let now = date("2026-12-10 12:00:00") // Thursday
        let weeks = Stats.perWeek(ws, weeks: 5, now: now, calendar: cal)
        #expect(weeks.map(\.workouts) == [1, 0, 1, 1, 2])
        #expect(weeks.map(\.gymDays) == [1, 0, 1, 1, 1])
        #expect(weeks.last?.weekStart == date("2026-12-07 00:00:00"))

        #expect(Stats.weekStreak(ws, now: now, calendar: cal) == 3)
        // Next week with nothing logged yet: streak still counts through last week.
        #expect(Stats.weekStreak(ws, now: date("2026-12-15 12:00:00"), calendar: cal) == 3)
        // Two empty weeks: streak broken.
        #expect(Stats.weekStreak(ws, now: date("2026-12-22 12:00:00"), calendar: cal) == 0)
        #expect(Stats.weekStreak(ws, minimumGymDays: 2, now: now, calendar: cal) == 0)
    }
}

@Suite struct RestTimerTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func startRemainingAndFinish() {
        let s = RestTimerState.start(seconds: 100, now: t0, setID: nil, exerciseName: "X", nextSetText: "90 lb x 8 (set 2 of 4)")
        #expect(s.remaining(at: t0) == 100)
        #expect(s.remaining(at: t0 + 40) == 60)
        #expect(s.progress(at: t0 + 25) == 0.75)
        #expect(s.remaining(at: t0 + 500) == 0 && s.isFinished(at: t0 + 100))
        #expect(s.startedAt == t0)
    }

    @Test func adjustPauseResume() {
        let s = RestTimerState.start(seconds: 90, now: t0, setID: UUID(), exerciseName: "X", nextSetText: "")
        let plus = s.adjusted(by: 15, now: t0 + 10)
        #expect(plus.remaining(at: t0 + 10) == 95 && plus.total == 105)
        let minus = s.adjusted(by: -100, now: t0 + 10) // clamps at 0 remaining
        #expect(minus.remaining(at: t0 + 10) == 0 && minus.total == 10)

        let paused = s.paused(at: t0 + 30)
        #expect(paused.isPaused && paused.remaining(at: t0 + 1000) == 60)
        #expect(paused.paused(at: t0 + 50) == paused)
        let pausedPlus = paused.adjusted(by: 15, now: t0 + 40)
        #expect(pausedPlus.remaining(at: t0 + 40) == 75)
        let resumed = paused.resumed(at: t0 + 200)
        #expect(!resumed.isPaused && resumed.remaining(at: t0 + 200) == 60 && resumed.endsAt == t0 + 260)
        #expect(resumed.resumed(at: t0 + 300) == resumed)
    }

    @Test func storePersistsAndClears() throws {
        let defaults = try #require(UserDefaults(suiteName: "gymcore.tests.\(UUID())"))
        let store = RestTimerStore(defaults: defaults)
        #expect(store.load() == nil)
        let s = RestTimerState.start(seconds: 60, now: t0, setID: UUID(), exerciseName: "Leg Press", nextSetText: "x")
        store.save(s)
        #expect(store.load() == s)
        store.save(nil)
        #expect(store.load() == nil)
    }

    @Test func settingsDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "gymcore.tests.\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        #expect(settings.defaultRest == 120 && settings.oneTapStart && settings.alwaysUpdateTemplate && settings.weeklyGoal == 3)
        settings.weeklyGoal = 4
        #expect(AppSettings(defaults: defaults).weeklyGoal == 4)
    }
}

@Suite struct FormatterTests {
    @Test func weights() {
        #expect(Fmt.weight(90) == "90")
        #expect(Fmt.weight(92.5) == "92.5")
        #expect(Fmt.weight(9340) == "9,340")
        #expect(Fmt.set(weight: 90, reps: 9) == "90 lb x 9")
        #expect(Fmt.set(weight: nil, reps: 9) == "9 reps")
    }

    @Test func durations() {
        #expect(Fmt.clock(100) == "1:40")
        #expect(Fmt.clock(45) == "0:45")
        #expect(Fmt.clock(3725) == "1:02:05")
        #expect(Fmt.duration(720) == "12m")
        #expect(Fmt.duration(3900) == "1h 5m")
        #expect(Fmt.duration(3600) == "1h")
        #expect(Fmt.duration(45) == "45s")
    }

    @Test func relativeDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Fmt.relative(now - 20, now: now) == "Just now")
        #expect(Fmt.relative(now - 12 * 60, now: now) == "12 minutes ago")
        #expect(Fmt.relative(now - 60, now: now) == "1 minute ago")
        #expect(Fmt.relative(now - 3 * 3600, now: now) == "3 hours ago")
        #expect(Fmt.relative(now - 7 * 86400, now: now) == "7 days ago")
        #expect(Fmt.relative(now - 30 * 86400, now: now) == "30 days ago")
        var c = Calendar(identifier: .gregorian); c.timeZone = newYork
        #expect(Fmt.relative(date("2026-11-03 10:00:00"), now: date("2026-12-10 10:00:00"), calendar: c) == "Nov 3, 2026")
    }

    @Test func ordinals() {
        #expect(Fmt.ordinal(1342) == "1,342nd")
        #expect(Fmt.ordinal(1350) == "1,350th")
        #expect(Fmt.ordinal(1) == "1st")
        #expect(Fmt.ordinal(11) == "11th")
        #expect(Fmt.ordinal(112) == "112th")
        #expect(Fmt.ordinal(23) == "23rd")
        #expect(Fmt.ordinal(101) == "101st")
    }
}

/// Records start from an exercise's second session: on the first, every set "beats" nothing, so nothing is celebrated.
@Suite struct FirstSessionRecordTests {
    @Test func firstSessionHasNoRecordsSecondDoes() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        let a = workout(ctx, ex, "2026-01-01 10:00:00", [(80, 8), (90, 5)])
        let b = workout(ctx, ex, "2026-01-03 10:00:00", [(95, 5)])
        try ctx.save()
        try Stats.recomputePRs(in: ctx)
        // The flags (history's record computation) are unchanged; only what counts as a record to show.
        #expect(a.sortedEntries[0].sortedSets.allSatisfy { $0.isPR })
        #expect(Stats.isFirstSession(a.sortedEntries[0]))
        #expect(Stats.recordSets(a.sortedEntries[0]).isEmpty)
        #expect(Stats.prCount(a) == 0)
        #expect(!Stats.isFirstSession(b.sortedEntries[0]))
        #expect(Stats.recordSets(b.sortedEntries[0]).count == 1)
        #expect(Stats.prCount(b) == 1)
    }

    /// Profile's recent records and the exercise's History tab follow the same rule as the workout header.
    @Test func recentRecordsAndExerciseHistorySkipTheFirstSession() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        let a = workout(ctx, ex, "2026-01-01 10:00:00", [(80, 8)])
        let b = workout(ctx, ex, "2026-01-03 10:00:00", [(95, 5)])
        try ctx.save()
        try Stats.recomputePRs(in: ctx)
        #expect(ProfileStats.recentPRs([a, b]).map(\.date) == [b.startedAt])
        let lines = HistoryStats.sessions(for: ex)
        #expect(lines.map { $0.sets.contains(where: \.isPR) } == [true, false]) // newest first
    }

    @Test func sessionWithOnlyWarmupsOrUnfinishedIsNotAFirstSession() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        ctx.insert(ex)
        workout(ctx, ex, "2026-01-01 10:00:00", [(50, 10)], types: [.warmup])
        let open = Workout(name: "Open", startedAt: date("2026-01-02 10:00:00")) // not finished
        ctx.insert(open)
        let oe = WorkoutExercise(order: 0, exercise: ex)
        open.entries.append(oe)
        oe.sets.append(SetEntry(order: 0, weight: 100, reps: 10, completedAt: open.startedAt))
        let real = workout(ctx, ex, "2026-01-03 10:00:00", [(100, 10)])
        let later = workout(ctx, ex, "2026-01-05 10:00:00", [(110, 10)])
        try ctx.save()
        try Stats.recomputePRs(in: ctx)
        #expect(Stats.isFirstSession(real.sortedEntries[0]))
        #expect(Stats.prCount(real) == 0)
        #expect(Stats.prCount(later) == 1)
    }

    @Test func sameExerciseTwiceInOneWorkoutCountsTheEarlierEntry() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Curl (Dumbbell)", category: .dumbbell, bodyPart: .arms)
        ctx.insert(ex)
        let w = workout(ctx, ex, "2026-01-01 10:00:00", [(20, 10)])
        let again = WorkoutExercise(order: 1, exercise: ex)
        w.entries.append(again)
        again.sets.append(SetEntry(order: 0, weight: 25, reps: 10, completedAt: w.startedAt))
        try ctx.save()
        try Stats.recomputePRs(in: ctx)
        #expect(Stats.isFirstSession(w.sortedEntries[0]))
        #expect(!Stats.isFirstSession(w.sortedEntries[1]))
        #expect(Stats.prCount(w) == 1)
    }
}

@Suite struct BlankSetTests {
    @Test func blankOnlyWhenNothingTypedOrShown() {
        #expect(WorkoutLogic.isBlank(SetEntry(order: 0), placeholder: (nil, nil)))
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0, reps: 8), placeholder: (nil, nil)))
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0, weight: 40), placeholder: (nil, nil)))
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0, seconds: 30), placeholder: (nil, nil)))
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0, distance: 1), placeholder: (nil, nil)))
        // Last time's or the template's numbers show in the pills: that set has numbers.
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0), placeholder: (90, nil)))
        #expect(!WorkoutLogic.isBlank(SetEntry(order: 0), placeholder: (nil, 10)))
    }
}
