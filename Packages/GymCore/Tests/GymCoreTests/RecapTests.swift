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

private func period(_ kind: RecapKind, _ day: String) -> RecapPeriod {
    .containing(date("\(day) 12:00:00"), kind: kind, calendar: cal)
}

@Suite struct RecapTests {
    let ctx: ModelContext
    let row: Exercise

    init() throws {
        ctx = try makeContext()
        row = Exercise(name: "Row", category: .machine, bodyPart: .back)
        ctx.insert(row)
    }

    @discardableResult
    private func workout(_ start: String, _ exercise: Exercise? = nil, minutes: Double = 10, sets: Int = 3, weight: Double = 100,
                         reps: Int = 10, finished: Bool = true) -> Workout {
        let s = date(start)
        let w = Workout(name: "Any name", startedAt: s, endedAt: finished ? s.addingTimeInterval(minutes * 60) : nil,
                        timeZoneID: newYork.identifier)
        ctx.insert(w)
        let e = WorkoutExercise(order: 0, exercise: exercise ?? row)
        w.entries.append(e)
        for i in 0..<sets { e.sets.append(SetEntry(order: i, weight: weight, reps: reps, completedAt: s)) }
        return w
    }

    private func all() throws -> [Workout] { try ctx.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])) }

    private func summary(_ kind: RecapKind, _ day: String) throws -> PeriodSummary {
        RecapStats.summary(try all(), period: period(kind, day), calendar: cal)
    }

    private func recap(_ kind: RecapKind, _ day: String, now: String) throws -> Recap {
        RecapStats.recap(try all(), period: period(kind, day), now: date(now), calendar: cal)
    }

    private func headline(_ kind: RecapKind, _ day: String, now: String) throws -> String {
        RecapStats.headline(try recap(kind, day, now: now), now: date(now), calendar: cal)
    }

    // MARK: Periods

    @Test func containingPreviousAndNextRoundTrip() {
        // DST weeks: Mar 2-8 2026 has 167 hours, Oct 26 - Nov 1 2026 has 169.
        #expect(period(.week, "2026-03-05").interval.duration == 167 * 3600)
        #expect(period(.week, "2026-10-28").interval.duration == 169 * 3600)
        for kind in RecapKind.allCases {
            var p = period(kind, "2023-12-31")
            for _ in 0..<170 {
                let next = p.next(calendar: cal)
                #expect(next.interval.start == p.interval.end)
                #expect(next.previous(calendar: cal) == p)
                #expect(RecapPeriod.containing(p.interval.start, kind: kind, calendar: cal) == p)
                #expect(RecapPeriod.containing(p.interval.end.addingTimeInterval(-1), kind: kind, calendar: cal) == p)
                let buckets = p.bucketIntervals(calendar: cal)
                #expect(buckets.first?.start == p.interval.start && buckets.last?.end == p.interval.end)
                #expect(zip(buckets, buckets.dropFirst()).allSatisfy { $0.end == $1.start })
                if kind == .week { #expect(buckets.count == 7) }
                if kind == .month { #expect((4...6).contains(buckets.count)) }
                if kind == .year { #expect(buckets.count == 12) }
                p = next
            }
        }
    }

    @Test func weeksStartMondayWhateverTheCalendarSays() {
        var sunday = cal
        sunday.firstWeekday = 1
        #expect(RecapPeriod.containing(date("2026-11-29 12:00:00"), kind: .week, calendar: sunday).interval.start == date("2026-11-23 00:00:00"))
    }

    @Test func runningIncludesTheStartAndNotTheEnd() {
        let p = period(.week, "2026-11-25")
        #expect(p.isRunning(now: date("2026-11-23 00:00:00")) && p.isRunning(now: date("2026-11-29 23:59:59")))
        #expect(!p.isRunning(now: date("2026-11-30 00:00:00")) && !p.isRunning(now: date("2026-11-22 23:59:59")))
    }

    @Test func titles() {
        func title(_ kind: RecapKind, _ day: String, now: String = "2026-12-29 12:00:00") -> String {
            period(kind, day).title(now: date(now), calendar: cal)
        }
        #expect(title(.week, "2026-12-29") == "This week")
        #expect(title(.week, "2026-11-25") == "Nov 23 – 29")
        #expect(title(.week, "2026-12-02") == "Nov 30 – Dec 6")
        #expect(title(.week, "2025-11-26") == "Nov 24 – 30, 2025")
        #expect(title(.week, "2026-01-01") == "Dec 29, 2025 – Jan 4, 2026")
        #expect(title(.month, "2026-11-25") == "November 2026")
        #expect(title(.month, "2026-12-25") == "December 2026")
        #expect(title(.year, "2026-11-25") == "2026")
    }

    // MARK: What belongs where

    @Test func weekAcrossNewYear() throws {
        workout("2025-12-30 10:00:00"); workout("2026-01-02 10:00:00")
        #expect(try summary(.week, "2026-01-01").totals.gymDays == 2)
        #expect(try summary(.week, "2026-01-01").buckets.map(\.gymDays) == [0, 1, 0, 0, 1, 0, 0])
        #expect(try summary(.year, "2025-06-01").totals.gymDays == 1)
        #expect(try summary(.month, "2026-01-15").totals.gymDays == 1)
        #expect(try summary(.month, "2026-01-15").buckets.map(\.gymDays) == [1, 0, 0, 0, 0])
    }

    @Test func aWorkoutBelongsToThePeriodItStartsIn() throws {
        workout("2026-11-30 23:50:00", minutes: 30) // Monday; ends Dec 1
        #expect(try summary(.month, "2026-11-15").totals.workouts == 1)
        #expect(try summary(.month, "2026-12-15").isEmpty)
        #expect(try summary(.week, "2026-11-30").buckets[0].workouts == 1)
    }

    @Test func mondayMidnightSplitsWeeks() throws {
        workout("2026-11-29 23:59:59", sets: 1); workout("2026-11-30 00:00:00", sets: 2)
        #expect(try summary(.week, "2026-11-23").totals.sets == 1)
        #expect(try summary(.week, "2026-11-30").totals.sets == 2)
    }

    @Test func theTimeZoneDecidesTheDay() throws {
        workout("2026-11-30 23:50:00") // 8:50 PM in Los Angeles, already December in London
        for (zone, inNovember) in [("America/Los_Angeles", true), ("Europe/London", false)] {
            var c = cal
            c.timeZone = TimeZone(identifier: zone)!
            let november = RecapPeriod.containing(date("2026-11-15 12:00:00"), kind: .month, calendar: c)
            #expect(RecapStats.summary(try all(), period: november, calendar: c).isEmpty == !inNovember)
        }
    }

    @Test func unfinishedAndPausedWorkoutsAreIgnored() throws {
        workout("2026-11-24 10:00:00", finished: false)
        workout("2026-11-24 11:00:00", finished: false).pausedAt = date("2026-11-24 11:05:00")
        let r = try recap(.week, "2026-11-24", now: "2026-11-25 12:00:00")
        #expect(r.current.isEmpty && r.lastWorkout == nil && r.lastActive == nil)
        // Next to a finished one they add nothing either.
        workout("2026-11-25 10:00:00", minutes: 10, sets: 2, reps: 5)
        let s = try summary(.week, "2026-11-24")
        #expect(s.totals == PeriodTotals(gymDays: 1, workouts: 1, sets: 2, volume: 1000))
        #expect(s.reps == 10 && s.activeTime == 600 && s.trainedDays.count == 1)
    }

    @Test func zeroWeightSetsCountWithoutVolume() throws {
        workout("2026-11-24 10:00:00", sets: 3, weight: 0, reps: 12)
        let s = try summary(.week, "2026-11-24")
        #expect(s.totals == PeriodTotals(gymDays: 1, workouts: 1, sets: 3, volume: 0) && s.reps == 36)
    }

    // MARK: Time

    @Test func aForgottenWorkoutIsCapped() throws {
        let long = workout("2026-11-24 10:00:00", minutes: 300 * 60, sets: 4)
        #expect(RecapStats.cappedDuration(long) == 40 * 60)
        #expect(RecapStats.cappedDuration(workout("2026-11-25 10:00:00", minutes: 25, sets: 4)) == 25 * 60)
        #expect(RecapStats.cappedDuration(workout("2026-11-26 10:00:00", minutes: 25, sets: 0)) == 0)
        let paused = workout("2026-11-27 10:00:00", minutes: 60, sets: 6)
        paused.pausedSeconds = 30 * 60
        #expect(RecapStats.cappedDuration(paused) == 30 * 60)
        #expect(try summary(.week, "2026-11-24").activeTime == 95 * 60)
    }

    // MARK: Records and gains

    @Test func theFirstSessionIsNotARecord() throws {
        workout("2026-11-02 10:00:00", weight: 100)
        workout("2026-11-04 10:00:00", weight: 110)
        workout("2026-11-06 10:00:00", weight: 105, reps: 10) // only a rep record
        Stats.computePRs(try all())
        let s = try summary(.month, "2026-11-15")
        #expect(s.records.map(\.weight) == [110] && s.records.first?.kinds == ["1RM", "Weight"])
        // The first session is looked up in the whole history, also when only this week's workouts are passed in.
        let week = RecapStats.summary(try all().filter { $0.startedAt > date("2026-11-03 00:00:00") }, period: period(.week, "2026-11-04"), calendar: cal)
        #expect(week.records.map(\.weight) == [110])
    }

    @Test func aRecordShowsTheRecordSetNotABetterLookingOne() throws {
        workout("2026-11-02 10:00:00", weight: 100, reps: 10) // est. 133
        let w = workout("2026-11-04 10:00:00", sets: 0)
        w.entries[0].sets.append(SetEntry(order: 0, weight: 90, reps: 11, completedAt: w.startedAt)) // est. 125, rep record only
        w.entries[0].sets.append(SetEntry(order: 1, weight: 105, reps: 1, completedAt: w.startedAt)) // heaviest
        Stats.computePRs(try all())
        let r = try summary(.month, "2026-11-15").records
        #expect(r.count == 1 && r.first?.weight == 105 && r.first?.kinds == ["Weight"])
    }

    /// `sessions`: the sets of one workout a day, from Mar 1.
    private func lift(_ name: String, _ sessions: [[(Double?, Int)]], category: ExerciseCategory = .machine) {
        let exercise = Exercise(name: name, category: category, bodyPart: .back)
        ctx.insert(exercise)
        for (day, sets) in sessions.enumerated() {
            let w = workout(String(format: "2026-03-%02d 10:00:00", day + 1), exercise, sets: 0)
            for (i, set) in sets.enumerated() {
                w.entries[0].sets.append(SetEntry(order: i, weight: set.0, reps: set.1, completedAt: w.startedAt))
            }
        }
    }

    @Test func gainsCompareTheBestSetsOfTheFirstAndLastFifth() throws {
        // Ten sessions: the first two and the last two count, the 500s between them do not.
        lift("Up", [100, 90, 500, 1, 1, 1, 1, 500, 120, 110].map { [($0, 8), (5, 20)] })
        lift("Nine", (0..<9).map { [(50 + Double($0), 1)] })
        let g = try summary(.year, "2026-06-01").gains
        #expect(g.map(\.name) == ["Up"]) // nine sessions are too few for a year
        #expect(g.first?.from == LiftSet(weight: 100, reps: 8) && g.first?.to == LiftSet(weight: 120, reps: 8))
        #expect(g.first?.sessions == 10 && abs((g.first?.percent ?? 0) - 20) < 0.001)
        #expect(g.first?.points.map(\.weight) == [100, 90, 500, 5, 5, 5, 5, 500, 120, 110]) // 5 x 20 beats 1 x 8
        #expect(g.first?.points.first?.date == date("2026-03-01 10:00:00"))
        #expect(try summary(.month, "2026-03-15").gains.map(\.name) == ["Up", "Nine"]) // fifth of nine = one session: 16%
        #expect(try summary(.week, "2026-03-04").gains.isEmpty)
    }

    @Test func aGainIsMoreWeightOrMoreRepsAtTheSameWeight() throws {
        func four(_ first: (Double?, Int), _ last: (Double?, Int)) -> [[(Double?, Int)]] { [[first], [(50, 5)], [(50, 5)], [last]] }
        lift("Small", four((100, 10), (105, 6))) // heavier with fewer reps still counts
        lift("Big", four((100, 10), (150, 10)))
        lift("Reps", four((100, 8), (100, 10)))
        lift("More reps", four((100, 8), (100, 12)))
        lift("Same", four((100, 10), (100, 10)))
        lift("Fewer reps", four((100, 10), (100, 8)))
        lift("Lighter", four((100, 5), (95, 20)))
        lift("Help", four((50, 8), (80, 8)), category: .assistedBodyweight)
        lift("Three", [[(100, 8)], [(110, 8)], [(120, 8)]])
        let g = try summary(.month, "2026-03-15").gains
        #expect(g.map(\.name) == ["Big", "Small", "More reps", "Reps"]) // more weight first, then more reps
        #expect(g.map(\.percent).last == 0 && g.last?.from.reps == 8 && g.last?.to.reps == 10)
    }

    @Test func gainsRankByPoundsThenPercent() throws {
        func four(_ from: Double, _ to: Double) -> [[(Double?, Int)]] { [[(from, 8)], [(5, 8)], [(5, 8)], [(to, 8)]] }
        lift("Light", four(10, 15)) // +5 lb, 50%
        lift("Heavy", four(100, 110)) // +10 lb, 10%
        lift("Middle", four(50, 55)) // +5 lb, 10%
        #expect(try summary(.month, "2026-03-15").gains.map(\.name) == ["Heavy", "Light", "Middle"])
    }

    @Test func aOneOffHeavyDayIsNotAGain() throws {
        // 15 sessions, so the last three are compared: 60 on one day only (twice), 55 on two days.
        lift("Repeated", [[(50, 8)]] + (0..<11).map { _ in [(50, 5)] } + [[(55, 8)], [(60, 5), (60, 5)], [(55, 10), (50, 12)]])
        lift("Never repeated", [[(50, 8)]] + (0..<11).map { _ in [(50, 5)] } + [[(60, 8)], [(70, 8)], [(80, 8)]])
        lift("Back to normal", [[(50, 8)]] + (0..<11).map { _ in [(50, 5)] } + [[(50, 8)], [(70, 8)], [(50, 8)]])
        let g = try summary(.year, "2026-06-01").gains
        #expect(g.map(\.name) == ["Repeated"])
        #expect(g.first?.to == LiftSet(weight: 55, reps: 10) && g.first?.points.map(\.weight).max() == 60)
    }

    @Test func gainsPickRealWeightedSets() throws {
        // Same weight: the set with more reps. Sets without weight, warm-ups and sets not done do not count.
        lift("Tie", [[(40, 8), (40, 12), (40, 10), (0, 99)], [(0, 10), (nil, 10)], [(45, 8)], [(45, 8)], [(60, 9), (60, 11), (55, 15)]])
        let last = try all().last!
        last.entries[0].sets.append(SetEntry(order: 8, type: .warmup, weight: 200, reps: 5, completedAt: last.startedAt))
        last.entries[0].sets.append(SetEntry(order: 9, weight: 300, reps: 5))
        let g = try summary(.month, "2026-03-15").gains
        #expect(g.count == 1 && g.first?.from == LiftSet(weight: 40, reps: 12) && g.first?.to == LiftSet(weight: 60, reps: 11))
        #expect(g.first?.sessions == 4 && g.first?.points.map(\.weight) == [40, 45, 45, 60]) // the day without weight is no session
    }

    // MARK: Rhythm

    @Test func rhythm() throws {
        // Mon, Wed, Wed, Mon: 2 each, Monday wins the tie. Days off: 1, 6, 11.
        for d in ["2026-03-02", "2026-03-04", "2026-03-11", "2026-03-23"] { workout("\(d) 18:10:00") }
        let s = try summary(.month, "2026-03-15")
        #expect(s.busiestWeekday == 2 && s.usualStartHour == 18)
        #expect(s.usualStartZone == newYork && ProfileStats.zoneLabel(newYork) == "ET")
        #expect(ProfileStats.zoneLabel(TimeZone(identifier: "America/Los_Angeles")!) == "PT")
        #expect(s.longestWeekRun == 2 && s.longestBreakDays == 11)
        #expect(s.trainedDays.first == date("2026-03-02 00:00:00") && s.trainedDays.count == 4)
    }

    // MARK: Empty periods, comparison, headline

    @Test func emptyPeriodPointsAtTheLastActiveOne() throws {
        workout("2026-12-11 19:00:00")
        workout("2026-11-02 10:00:00")
        let r = try recap(.week, "2026-12-29", now: "2026-12-29 12:00:00")
        #expect(r.current.isEmpty && r.previous == nil)
        #expect(r.lastWorkout == date("2026-12-11 19:00:00") && r.lastActive == period(.week, "2026-12-11"))
        #expect(r.current.activeTime == 0 && r.current.busiestWeekday == nil && r.current.usualStartHour == nil)
        #expect(r.current.buckets == [PeriodTotals](repeating: PeriodTotals(), count: 7))
        // Browsing back to an empty week: the last one before it, not after.
        #expect(try recap(.week, "2026-11-18", now: "2026-12-29 12:00:00").lastActive == period(.week, "2026-11-02"))
        #expect(try recap(.week, "2026-10-01", now: "2026-12-29 12:00:00").lastActive == nil)
    }

    @Test func aRunningPeriodComparesUpToTheSamePoint() throws {
        workout("2026-12-01 10:00:00", sets: 2); workout("2026-12-04 10:00:00", sets: 9) // Tue, Fri
        workout("2026-12-08 09:00:00", sets: 3)                                           // Tue
        #expect(try recap(.week, "2026-12-08", now: "2026-12-08 12:00:00").previous?.totals.sets == 2)
        #expect(try recap(.week, "2026-12-08", now: "2026-12-14 12:00:00").previous?.totals.sets == 11) // over: all of it
        #expect(try recap(.week, "2026-12-01", now: "2026-12-14 12:00:00").previous == nil) // nothing before
        // Late in a long month: all of the short one before. A year: same date, also after a leap day.
        workout("2027-02-28 23:00:00"); workout("2027-03-01 10:00:00")
        #expect(try recap(.month, "2027-03-01", now: "2027-03-31 08:00:00").previous?.totals.workouts == 1)
        workout("2028-12-10 10:00:00", sets: 1); workout("2028-12-12 10:00:00", sets: 1); workout("2029-01-05 10:00:00")
        #expect(try recap(.year, "2029-01-05", now: "2029-12-11 10:00:00").previous?.totals.sets == 1)
    }

    @Test func headlines() throws {
        #expect(try headline(.week, "2026-12-29", now: "2026-12-29 12:00:00") == "No workouts yet.")
        #expect(try headline(.month, "2026-10-29", now: "2026-12-29 12:00:00") == "No workouts in October 2026.")
        workout("2026-12-11 19:00:00"); workout("2026-12-10 19:00:00"); workout("2026-12-10 19:30:00")
        #expect(try headline(.week, "2026-12-11", now: "2026-12-11 21:00:00") == "2 gym days this week")
        #expect(try headline(.week, "2026-12-11", now: "2026-12-29 12:00:00") == "2 gym days, Dec 7 – 13")
        #expect(try headline(.month, "2026-12-11", now: "2026-12-29 12:00:00") == "2 gym days this month")
        #expect(try headline(.year, "2026-12-11", now: "2027-01-02 12:00:00") == "2 gym days in 2026")
        #expect(try headline(.week, "2026-12-29", now: "2026-12-29 12:00:00") == "No workouts this week. Last workout: Dec 11.")
        #expect(try headline(.year, "2027-01-02", now: "2027-01-02 12:00:00") == "No workouts this year. Last workout: Dec 11, 2026.")
        #expect(try headline(.week, "2026-12-15", now: "2026-12-29 12:00:00") == "No workouts, Dec 14 – 20. Last workout before that: Dec 11.")
        workout("2026-06-01 10:00:00")
        #expect(try headline(.month, "2026-06-01", now: "2026-12-29 12:00:00") == "1 gym day in June 2026")
    }

    @Test func muscleScoresOnlyWhenAsked() throws {
        workout("2026-11-24 10:00:00", sets: 4)
        let p = period(.week, "2026-11-24")
        #expect(RecapStats.summary(try all(), period: p, calendar: cal).muscleScores.isEmpty)
        #expect(RecapStats.summary(try all(), period: p, calendar: cal) { MuscleCoverage.muscles(for: $0, media: nil) }.muscleScores == [.upperBack: 4])
    }
}
