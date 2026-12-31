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

/// One finished (or unfinished) workout of `exercise` with `sets` working sets of weight x reps, plus warm-ups.
@discardableResult
private func workout(_ ctx: ModelContext, _ exercise: Exercise, _ start: String, minutes: Double = 10, sets: Int = 3,
                     weight: Double = 100, reps: Int = 10, warmups: Int = 0, finished: Bool = true) -> Workout {
    let s = date(start)
    let w = Workout(name: exercise.name, startedAt: s, endedAt: finished ? s.addingTimeInterval(minutes * 60) : nil,
                    timeZoneID: newYork.identifier)
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: exercise)
    w.entries.append(e)
    for i in 0..<warmups { e.sets.append(SetEntry(order: i, type: .warmup, weight: 20, reps: 10, completedAt: s)) }
    for i in 0..<sets { e.sets.append(SetEntry(order: warmups + i, weight: weight, reps: reps, completedAt: s)) }
    return w
}

private func all(_ ctx: ModelContext) throws -> [Workout] { try ctx.fetch(FetchDescriptor<Workout>()) }

@Suite struct ProfileMetricsTests {
    let now = date("2026-12-10 12:00:00") // Thursday; this week = Mon Dec 7..., last week = Mon Nov 30...

    private func setup() throws -> (ModelContext, Exercise, Exercise) {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let legs = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        ctx.insert(chest); ctx.insert(legs)
        return (ctx, chest, legs)
    }

    @Test func weekComparisonSplitsOnMondayMidnight() throws {
        let (ctx, chest, legs) = try setup()
        workout(ctx, chest, "2026-12-07 00:05:00", sets: 2, warmups: 1)    // this week, Monday just after midnight
        workout(ctx, legs, "2026-12-07 00:20:00", sets: 3)                  // same day
        workout(ctx, chest, "2026-12-06 23:55:00", sets: 4, weight: 50)     // last week, Sunday night
        workout(ctx, chest, "2026-11-30 00:00:00", sets: 1)                 // last week, first second
        workout(ctx, chest, "2026-11-29 23:59:00", sets: 9)                 // two weeks ago: out
        workout(ctx, chest, "2026-12-10 11:00:00", sets: 9, finished: false) // unfinished: out
        let c = ProfileStats.weekComparison(try all(ctx), now: now, calendar: cal)
        #expect(c.thisWeek == PeriodTotals(gymDays: 1, workouts: 2, sets: 5, volume: 5000))
        #expect(c.lastWeek == PeriodTotals(gymDays: 2, workouts: 2, sets: 5, volume: 4 * 500 + 1000))
    }

    @Test func emptyWeekAndFreshInstallAreZeros() throws {
        let (ctx, chest, _) = try setup()
        #expect(ProfileStats.weekComparison([], now: now, calendar: cal) == WeekComparison())
        workout(ctx, chest, "2026-11-20 10:00:00")
        let c = ProfileStats.weekComparison(try all(ctx), now: now, calendar: cal)
        #expect(c.thisWeek == PeriodTotals() && c.lastWeek == PeriodTotals())
        let d = ProfileStats.dashboard([], now: now, calendar: cal)
        #expect(d.longestStreak == 0 && d.totalSets == 0 && d.averageVisit == nil && d.usualStartHour == nil)
        #expect(d.recentPRs.isEmpty && d.topBySets[.all] == [])
        #expect(d.bodyParts[.weeks4]?.map(\.sets) == [0, 0, 0, 0, 0, 0])
    }

    @Test func dstWeekCountsBothSidesOfTheClockChange() throws {
        // US clocks fall back Sun Nov 1 2026 02:00; that week (Oct 26 - Nov 1) is 169 hours long.
        let (ctx, chest, _) = try setup()
        workout(ctx, chest, "2026-10-26 00:30:00", sets: 1)
        workout(ctx, chest, "2026-11-01 23:30:00", sets: 2) // after the change, still the same week
        workout(ctx, chest, "2026-11-02 00:10:00", sets: 4) // next week
        let c = ProfileStats.weekComparison(try all(ctx), now: date("2026-11-04 12:00:00"), calendar: cal)
        #expect(c.lastWeek.workouts == 2 && c.lastWeek.sets == 3 && c.lastWeek.gymDays == 2)
        #expect(c.thisWeek.workouts == 1 && c.thisWeek.sets == 4)
        // Spring forward (Mar 8 2026) week: 167 hours, still one week, streak unbroken.
        workout(ctx, chest, "2026-03-02 10:00:00"); workout(ctx, chest, "2026-03-09 10:00:00")
        workout(ctx, chest, "2026-03-16 10:00:00")
        #expect(ProfileStats.longestWeekStreak(try all(ctx), calendar: cal) == 3)
    }

    @Test func longestStreakFindsTheBestRunNotTheCurrentOne() throws {
        let (ctx, chest, _) = try setup()
        for d in ["2026-01-05", "2026-01-12", "2026-01-19", "2026-01-26"] { workout(ctx, chest, "\(d) 10:00:00") } // 4 weeks
        workout(ctx, chest, "2026-01-27 10:00:00") // same week again: still 4
        for d in ["2026-12-01", "2026-12-09"] { workout(ctx, chest, "\(d) 10:00:00") } // current run: 2
        workout(ctx, chest, "2026-06-01 10:00:00", finished: false) // unfinished: ignored
        let w = try all(ctx)
        #expect(ProfileStats.longestWeekStreak(w, calendar: cal) == 4)
        #expect(Stats.weekStreak(w, now: now, calendar: cal) == 2)
    }

    @Test func averageVisitIsFirstStartToLastEndPerDay() throws {
        let (ctx, chest, legs) = try setup()
        workout(ctx, chest, "2026-12-08 18:00:00", minutes: 10)
        workout(ctx, legs, "2026-12-08 18:40:00", minutes: 20) // day 1: 18:00 -> 19:00 = 60 min
        workout(ctx, chest, "2026-12-09 07:00:00", minutes: 30) // day 2: 30 min
        #expect(ProfileStats.averageVisit(try all(ctx), calendar: cal) == 45 * 60)
    }

    @Test func averageVisitIgnoresAWorkoutFinishedDaysLater() throws {
        // Start 0:00, pause 0:10, resume 3 days later, finish 20 min after: must not make a 72 h visit.
        let (ctx, chest, legs) = try setup()
        let w = workout(ctx, chest, "2026-12-01 00:00:00", minutes: 3 * 24 * 60 + 30)
        w.pausedSeconds = 3 * 24 * 3600 - 20 * 60
        #expect(ProfileStats.averageVisit(try all(ctx), calendar: cal) == nil)
        workout(ctx, legs, "2026-12-02 18:00:00", minutes: 40)
        #expect(ProfileStats.averageVisit(try all(ctx), calendar: cal) == 40 * 60)
    }

    @Test func usualStartHourIsTheCommonestFirstWorkoutHour() throws {
        let (ctx, chest, legs) = try setup()
        workout(ctx, chest, "2026-12-01 18:10:00"); workout(ctx, legs, "2026-12-01 19:30:00") // only 18 counts
        workout(ctx, chest, "2026-12-02 18:50:00")
        workout(ctx, chest, "2026-12-03 07:00:00"); workout(ctx, chest, "2026-12-04 07:15:00")
        #expect(ProfileStats.usualStartHour(try all(ctx), calendar: cal) == 7) // 7 and 18 tie: earlier wins
        workout(ctx, chest, "2026-12-05 18:00:00")
        #expect(ProfileStats.usualStartHour(try all(ctx), calendar: cal) == 18)
    }

    /// Profile showed "2-3 PM" for 5 PM workouts once the phone was set to Pacific: the hour is read where it was done.
    @Test func usualStartHourIsReadOnTheClockWhereItWasDone() throws {
        let (ctx, chest, _) = try setup()
        var pacific = cal
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        workout(ctx, chest, "2026-12-01 17:30:00"); workout(ctx, chest, "2026-12-02 17:10:00")
        #expect(ProfileStats.usualStartHour(try all(ctx), calendar: pacific) == 17)
        // Not recorded (saved before zones were): the Strong export's zone.
        for w in try all(ctx) { w.timeZoneID = nil }
        #expect(ProfileStats.usualStartHour(try all(ctx), calendar: pacific) == 17)
        // Three workouts done in Pacific at 2 PM there.
        for day in ["2026-12-03", "2026-12-04", "2026-12-05"] {
            workout(ctx, chest, "\(day) 17:00:00").timeZoneID = "America/Los_Angeles"
        }
        #expect(ProfileStats.usualStartHour(try all(ctx), calendar: pacific) == 14)
    }

    @Test func aNewWorkoutRecordsThePhonesZone() {
        #expect(Workout(name: "Any").timeZoneID == TimeZone.current.identifier)
        #expect(Workout(name: "Any", timeZoneID: nil).timeZone == Workout.homeTimeZone)
        #expect(Workout(name: "Any", timeZoneID: "Not/AZone").timeZone == Workout.homeTimeZone)
    }

    @Test func rangeStarts() {
        #expect(StatsRange.weeks4.start(now: now, calendar: cal) == date("2026-11-13 00:00:00"))
        #expect(StatsRange.months3.start(now: now, calendar: cal) == date("2026-09-10 00:00:00"))
        #expect(StatsRange.year.start(now: now, calendar: cal) == date("2025-12-10 00:00:00"))
        #expect(StatsRange.all.start(now: now, calendar: cal) == nil)
    }

    @Test func bodyPartCountsKeepZerosForMainPartsAndSkipWarmups() throws {
        let (ctx, chest, legs) = try setup()
        let cardio = Exercise(name: "Bike", category: .cardio, bodyPart: .cardio)
        ctx.insert(cardio)
        workout(ctx, chest, "2026-12-01 10:00:00", sets: 3, warmups: 2)
        workout(ctx, legs, "2026-11-12 23:59:00", sets: 5) // the day before the 4-week range
        workout(ctx, cardio, "2026-12-02 10:00:00", sets: 1)
        let rows = ProfileStats.bodyPartCounts(try all(ctx), since: StatsRange.weeks4.start(now: now, calendar: cal))
        #expect(rows.first == BodyPartCount(bodyPart: .chest, sets: 3))
        #expect(rows.contains(BodyPartCount(bodyPart: .legs, sets: 0)))
        #expect(rows.contains(BodyPartCount(bodyPart: .cardio, sets: 1)))
        #expect(!rows.contains { $0.bodyPart == .fullBody })
        #expect(rows.count == 7)
        #expect(ProfileStats.bodyPartCounts(try all(ctx), since: nil).first == BodyPartCount(bodyPart: .legs, sets: 5))
    }

    @Test func topExercisesBySetsWithOneRMTrend() throws {
        let (ctx, chest, legs) = try setup()
        let start = StatsRange.months3.start(now: now, calendar: cal)! // Sep 10; middle ~ Oct 25
        workout(ctx, chest, "2026-09-20 10:00:00", sets: 3, weight: 100, reps: 10) // 1RM 133.3
        workout(ctx, chest, "2026-12-01 10:00:00", sets: 3, weight: 110, reps: 10) // 1RM 146.7: up
        workout(ctx, chest, "2026-12-02 10:00:00", sets: 2, weight: 200, reps: 15) // over 12 reps: not a 1RM
        workout(ctx, legs, "2026-09-15 10:00:00", sets: 4, weight: 200, reps: 5)
        workout(ctx, legs, "2026-11-30 10:00:00", sets: 4, weight: 180, reps: 5, warmups: 3) // down
        workout(ctx, legs, "2026-08-01 10:00:00", sets: 50) // before the range
        let top = ProfileStats.topExercisesBySets(try all(ctx), since: start, now: now)
        #expect(top.map(\.name) == ["Chest Press (Machine)", "Leg Press"])
        #expect(top.map(\.sets) == [8, 8]) // chest 3+3+2, legs 4+4 (warm-ups out): tie -> name
        #expect(top.map(\.sessions) == [3, 2])
        #expect(abs((top[0].bestOneRM ?? 0) - 110 * 36 / 27) < 0.001)
        #expect(top[0].trend == .up && top[1].trend == .down)
        // Only one half has data: no arrow.
        let recent = ProfileStats.topExercisesBySets(try all(ctx), since: StatsRange.weeks4.start(now: now, calendar: cal), now: now)
        #expect(recent.first { $0.name == "Leg Press" }?.trend == nil)
    }

    @Test func recentPRsNewestFirstWithKinds() throws {
        let (ctx, chest, legs) = try setup()
        workout(ctx, chest, "2026-11-01 10:00:00", weight: 100, reps: 10)
        workout(ctx, chest, "2026-11-08 10:00:00", weight: 90, reps: 10)  // rep PR only (first time at 90)
        workout(ctx, legs, "2026-11-09 10:00:00", weight: 200, reps: 5)
        workout(ctx, chest, "2026-11-15 10:00:00", weight: 105, reps: 8)  // 1RM 130.3 < 133.3: no 1RM PR
        workout(ctx, chest, "2026-11-20 10:00:00", weight: 105, reps: 8, finished: false)
        Stats.computePRs(try all(ctx).filter { $0.endedAt != nil }.sorted { $0.startedAt < $1.startedAt })
        let prs = ProfileStats.recentPRs(try all(ctx), limit: 2)
        #expect(prs.map(\.exerciseName) == ["Chest Press (Machine)", "Leg Press"])
        #expect(prs[0].date == date("2026-11-15 10:00:00") && prs[0].weight == 105 && prs[0].reps == 8)
        #expect(prs[0].kinds == ["Weight", "Reps"]) // volume 840 < 1000, first time at 105 lb
        #expect(ProfileStats.recentPRs(try all(ctx)).count == 4) // 90 lb was a first: rep PR
    }
}
