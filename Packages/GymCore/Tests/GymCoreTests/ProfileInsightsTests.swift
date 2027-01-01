import Foundation
import SwiftData
import Testing
@testable import GymCore

private var cal: Calendar {
    var c = Stats.calendar
    c.timeZone = newYork
    return c
}

private func date(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

/// One finished workout of `exercise` with one working set per (weight, reps), plus a warm-up.
@discardableResult
private func workout(_ ctx: ModelContext, _ exercise: Exercise, _ start: String, _ sets: [(Double, Int)],
                     finished: Bool = true) -> Workout {
    let s = date(start)
    let w = Workout(name: exercise.name, startedAt: s, endedAt: finished ? s.addingTimeInterval(600) : nil,
                    timeZoneID: newYork.identifier)
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: exercise)
    w.entries.append(e)
    e.sets.append(SetEntry(order: 0, type: .warmup, weight: 500, reps: 10, completedAt: s))
    for (i, set) in sets.enumerated() { e.sets.append(SetEntry(order: i + 1, weight: set.0, reps: set.1, completedAt: s)) }
    return w
}

private func all(_ ctx: ModelContext) throws -> [Workout] { try ctx.fetch(FetchDescriptor<Workout>()) }

@Suite(.serialized) struct ProfileInsightsTests {
    let now = date("2026-12-10 12:00:00") // Thursday

    private func week(_ day: String, _ gymDays: Int) -> Stats.WeekCount {
        Stats.WeekCount(weekStart: date("\(day) 00:00:00"), workouts: gymDays, gymDays: gymDays)
    }

    // MARK: Consistency

    @Test func consistencyCountsFullWeeksOnGoalAndThisWeekSeparately() {
        // 13 weeks, oldest first; the last one is this week (Dec 7) and is never judged.
        let starts = (0..<13).map { cal.date(byAdding: .weekOfYear, value: $0 - 12, to: date("2026-12-07 00:00:00"))! }
        let days = [3, 4, 2, 3, 0, 3, 3, 1, 3, 5, 3, 2, 1]
        let weeks = zip(starts, days).map { Stats.WeekCount(weekStart: $0, workouts: $1, gymDays: $1) }
        let c = ProfileInsights.consistency(weeks, firstWorkout: date("2024-03-25 18:00:00"), goal: 3, calendar: cal)
        #expect(c == GoalConsistency(thisWeek: 1, goal: 3, weeksOnGoal: 8, weeks: 12))
        #expect(c.text == "1 of 3 this week · 8 of the last 12 weeks on goal")
    }

    @Test func consistencyOnlyCountsWeeksSinceTheFirstWorkout() {
        let weeks = [week("2026-11-23", 0), week("2026-11-30", 3), week("2026-12-07", 2)]
        let mid = ProfileInsights.consistency(weeks, firstWorkout: date("2026-12-02 18:00:00"), goal: 3, calendar: cal)
        #expect(mid.weeks == 1 && mid.weeksOnGoal == 1)
        #expect(mid.text == "2 of 3 this week · last week on goal")
        let new = ProfileInsights.consistency(weeks, firstWorkout: date("2026-12-08 18:00:00"), goal: 3, calendar: cal)
        #expect(new.text == "2 of 3 this week")
        let none = ProfileInsights.consistency([week("2026-12-07", 0)], firstWorkout: nil, goal: 4, calendar: cal)
        #expect(none.text == "0 of 4 this week")
        let under = ProfileInsights.consistency(weeks, firstWorkout: date("2026-11-30 08:00:00"), goal: 4, calendar: cal)
        #expect(under.text == "2 of 4 this week · last week under goal")
    }

    // MARK: Lift trends

    @Test func liftTrendsTellUpFlatSlippingAndStuckInRealSets() throws {
        let ctx = try makeContext()
        let row = Exercise(name: "Seated Row", category: .cable, bodyPart: .back)
        let curl = Exercise(name: "Curl", category: .dumbbell, bodyPart: .arms)
        let press = Exercise(name: "Press", category: .machine, bodyPart: .chest)
        let dip = Exercise(name: "Assisted Dip", category: .assistedBodyweight, bodyPart: .arms)
        let old = Exercise(name: "Old", category: .machine, bodyPart: .legs)
        [row, curl, press, dip, old].forEach { ctx.insert($0) }
        // Row: 85 x 10 -> 100 x 8 (heavier, fewer reps, still stronger).
        workout(ctx, row, "2026-10-02 18:00:00", [(80, 10), (85, 10)])
        workout(ctx, row, "2026-10-20 18:00:00", [(90, 10)])
        workout(ctx, row, "2026-12-08 18:00:00", [(100, 8), (95, 8)])
        // Curl: the same top set, 30 x 10, five sessions in a row: stuck.
        for d in ["2026-10-01", "2026-11-01", "2026-11-10", "2026-11-20", "2026-12-01"] { workout(ctx, curl, "\(d) 18:00:00", [(30, 10), (25, 10)]) }
        // Press: 100 x 10 -> 90 x 10: slipping. One more session on the same day as another counts once.
        workout(ctx, press, "2026-10-05 18:00:00", [(100, 10)])
        workout(ctx, press, "2026-10-05 19:00:00", [(60, 10)])
        workout(ctx, press, "2026-11-05 18:00:00", [(95, 10)])
        workout(ctx, press, "2026-12-05 18:00:00", [(90, 10)])
        // Assisted, and a lift from before the range: left out. Unfinished: left out.
        for d in ["2026-10-01", "2026-11-01", "2026-12-01"] { workout(ctx, dip, "\(d) 18:00:00", [(50, 10)]) }
        for d in ["2026-06-01", "2026-07-01", "2026-08-01"] { workout(ctx, old, "\(d) 18:00:00", [(50, 10)]) }
        workout(ctx, row, "2026-12-09 18:00:00", [(300, 10)], finished: false)

        let trends = ProfileInsights.liftTrends(try all(ctx), since: date("2026-09-10 00:00:00"), now: now, calendar: cal)
        #expect(trends.map(\.name) == ["Curl", "Press", "Seated Row"]) // most sessions first, then name
        let r = try #require(trends.first { $0.name == "Seated Row" })
        #expect(r.from == LiftSet(weight: 85, reps: 10) && r.to == LiftSet(weight: 100, reps: 8))
        #expect(r.direction == .up && r.stuck == nil && r.sessions == 3)
        #expect(r.since == date("2026-10-02 00:00:00"))
        let p = try #require(trends.first { $0.name == "Press" })
        #expect(p.direction == .slipping && p.sessions == 3 && p.from == LiftSet(weight: 100, reps: 10))
        let c = try #require(trends.first { $0.name == "Curl" })
        #expect(c.stuck == 5 && c.to == LiftSet(weight: 30, reps: 10) && c.direction == .flat)
    }

    /// Stuck names the set that repeated (the heaviest), not a lighter high-rep set that scores higher.
    @Test func stuckShowsTheSetThatRepeated() throws {
        let ctx = try makeContext()
        let press = Exercise(name: "Press", category: .machine, bodyPart: .chest)
        ctx.insert(press)
        for d in 1...5 { workout(ctx, press, "2026-12-0\(d) 18:00:00", [(100, 8), (90, 15)]) }
        let row = try #require(ProfileInsights.liftTrends(try all(ctx), since: date("2026-11-01 00:00:00"), now: now, calendar: cal).first)
        #expect(row.stuck == 5 && row.to == LiftSet(weight: 100, reps: 8))
    }

    @Test func liftTrendsNeedThreeSessions() throws {
        let ctx = try makeContext()
        let row = Exercise(name: "Seated Row", category: .cable, bodyPart: .back)
        ctx.insert(row)
        workout(ctx, row, "2026-10-02 18:00:00", [(80, 10)])
        workout(ctx, row, "2026-11-02 18:00:00", [(90, 10)])
        #expect(ProfileInsights.liftTrends(try all(ctx), since: date("2026-09-10 00:00:00"), now: now, calendar: cal).isEmpty)
    }

    // MARK: Not trained

    @Test func notTrainedListsMainPartsIdleTenDaysOrMore() throws {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press", category: .machine, bodyPart: .chest)
        let legs = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        let arms = Exercise(name: "Curl", category: .dumbbell, bodyPart: .arms)
        [chest, legs, arms].forEach { ctx.insert($0) }
        workout(ctx, chest, "2026-11-01 18:00:00", [(100, 10)])
        workout(ctx, legs, "2026-12-01 00:00:00", [(100, 10)])   // 9 days ago (Dec 1 .. Dec 10): still recent
        workout(ctx, arms, "2026-11-30 23:59:00", [(30, 10)])     // 10 days ago: idle
        workout(ctx, chest, "2026-12-09 18:00:00", [(100, 10)], finished: false) // unfinished: does not count
        let first = date("2026-11-01 18:00:00")
        let parts = ProfileInsights.notTrained(try all(ctx), firstWorkout: first, now: now, calendar: cal)
        // Back, shoulders and core were never trained: not part of this user's routine, so not nagged about.
        #expect(parts == [.chest, .arms])
        #expect(ProfileInsights.notTrainedText(parts) == "Not trained in 10+ days: chest, arms")
        #expect(ProfileInsights.notTrainedText([]) == nil)
        #expect(ProfileInsights.notTrainedText(ProfileStats.mainBodyParts) == "Nothing trained in 10+ days")
    }

    @Test func notTrainedStaysQuietForANewUser() throws {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press", category: .machine, bodyPart: .chest)
        ctx.insert(chest)
        workout(ctx, chest, "2026-12-01 18:00:00", [(100, 10)]) // 9 days ago: too new to judge
        #expect(ProfileInsights.notTrained(try all(ctx), firstWorkout: date("2026-12-01 18:00:00"), now: now, calendar: cal).isEmpty)
        #expect(ProfileInsights.notTrained([], firstWorkout: nil, now: now, calendar: cal).isEmpty)
    }

    // MARK: Real export

    @Test func realExport() throws {
        let ctx = try makeContext()
        _ = try StrongCSVImporter.run(String(contentsOf: realCSVURL, encoding: .utf8), context: ctx, timeZone: newYork)
        try ctx.save()
        let workouts = try all(ctx)
        let first = workouts.map(\.startedAt).min()
        // Last workout Dec 11 2026; Dec 29 is 18 days later, so every part he trains is idle. He never trains core
        // (none of his exercises is core), so it is never listed: the line would otherwise show every day.
        #expect(ProfileInsights.notTrained(workouts, firstWorkout: first, now: date("2026-12-29 12:00:00"), calendar: cal)
                == [.chest, .back, .shoulders, .arms, .legs])
        // Dec 12: the week of Dec 7 trained everything he usually does: nothing to say.
        #expect(ProfileInsights.notTrained(workouts, firstWorkout: first, now: date("2026-12-12 12:00:00"), calendar: cal).isEmpty)

        let day = date("2026-12-12 12:00:00")
        let trends = ProfileInsights.liftTrends(workouts, since: StatsRange.months3.start(now: day, calendar: cal)!, now: day,
                                                calendar: cal)
        #expect(trends.count == 5 && trends.allSatisfy { $0.sessions >= 3 })
        // 10 sessions each since Sep 12; counted straight from the CSV (first and last 2 sessions, warm-ups out).
        #expect(trends.map(\.name) == ["Chest Press (Machine)", "Hip Adductor (Machine)", "Lat Pulldown (Cable)",
                                       "Leg Extension (Machine)", "Seated Row (Cable)"])
        let chest = trends[0], adductor = trends[1], row = trends[4]
        #expect(chest.from == LiftSet(weight: 100, reps: 8) && chest.to == LiftSet(weight: 90, reps: 9) && chest.direction == .slipping)
        #expect(adductor.from == LiftSet(weight: 100, reps: 15) && adductor.to == LiftSet(weight: 115, reps: 12) && adductor.direction == .up)
        #expect(row.from == row.to && row.direction == .flat && row.stuck == nil)
        #expect(chest.since == date("2026-09-14 00:00:00"))

        let weeks = Stats.perWeek(workouts, weeks: 13, now: day, calendar: cal)
        let c = ProfileInsights.consistency(weeks, firstWorkout: first, goal: 3, calendar: cal)
        #expect(c.weeks == 12 && c.thisWeek == 3)
        #expect(c.text == "3 of 3 this week · 7 of the last 12 weeks on goal")
    }
}
