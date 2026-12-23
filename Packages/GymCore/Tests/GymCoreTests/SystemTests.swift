import Foundation
import SwiftData
import Testing
@testable import GymCore

private var nyCal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2
    c.timeZone = newYork
    return c
}

private func at(_ s: String) -> Date { StrongColumns.dateFormatter(newYork).date(from: s)! }

/// Finished one-exercise workout with completed (weight, reps) sets.
@discardableResult
private func finished(_ ctx: ModelContext, _ ex: Exercise, _ start: String, _ sets: [(Double, Int)], minutes: Double = 10) -> Workout {
    let w = Workout(name: ex.name, startedAt: at(start), endedAt: at(start).addingTimeInterval(minutes * 60))
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: ex)
    w.entries.append(e)
    for (i, s) in sets.enumerated() {
        e.sets.append(SetEntry(order: i, weight: s.0, reps: s.1, completedAt: w.startedAt, restSeconds: 90))
    }
    return w
}

/// Active workout with `count` empty sets, rests 90 s; optional template id.
private func active(_ ctx: ModelContext, _ ex: Exercise, count: Int, templateID: UUID? = nil) -> Workout {
    let w = Workout(name: "Chest Press Machine", startedAt: at("2026-12-09 19:00:00"), templateID: templateID)
    ctx.insert(w)
    let e = WorkoutExercise(order: 0, exercise: ex)
    w.entries.append(e)
    for i in 0..<count { e.sets.append(SetEntry(order: i, restSeconds: i == count - 1 ? 0 : 90)) }
    return w
}

@Suite struct QuickSetTests {
    @Test func completeUsesPreviousValuesStartsRestAndIsIdempotent() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        finished(ctx, ex, "2026-12-01 19:00:00", [(80, 10), (90, 9), (90, 8)])
        let w = active(ctx, ex, count: 3)
        try ctx.save()

        let first = w.sortedEntries[0].sortedSets[0]
        let now = at("2026-12-09 19:05:00")
        let outcome = try QuickSet.complete(setID: first.id, in: ctx, currentTimer: nil, now: now)
        guard case .completed(let timer?) = outcome else { Issue.record("expected a rest timer, got \(outcome)"); return }
        #expect(first.weight == 80 && first.reps == 10 && first.completedAt == now)
        #expect(timer.setID == first.id && timer.total == 90 && timer.endsAt == now.addingTimeInterval(90))
        #expect(timer.nextSetText == "90 lb x 9 (set 2 of 3)")
        #expect(timer.nextSetNumber == 2 && timer.setCount == 3)
        #expect(timer.exerciseName == "Chest Press (Machine)" && timer.workoutName == "Chest Press Machine")

        // Replaying the same command (double tap, retried intent) changes nothing.
        let again = try QuickSet.complete(setID: first.id, in: ctx, currentTimer: timer, now: now.addingTimeInterval(30))
        #expect(again == .alreadyCompleted)
        #expect(first.completedAt == now && first.restTakenSeconds == nil)
    }

    @Test func completeRecordsRestTakenAndKeepsTypedValues() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
        ctx.insert(ex)
        let w = active(ctx, ex, count: 2)
        let sets = w.sortedEntries[0].sortedSets
        sets[1].weight = 100
        sets[1].reps = 6
        try ctx.save()
        let t0 = at("2026-12-09 19:05:00")
        guard case .completed(let timer?) = try QuickSet.complete(setID: sets[0].id, in: ctx, currentTimer: nil, now: t0) else {
            Issue.record("no timer"); return
        }
        #expect(sets[0].weight == nil && sets[0].reps == nil) // no template, no history: stays empty
        #expect(timer.nextSetText == "100 lb x 6 (set 2 of 2)")

        // Last set has rest off: completes with no timer and records 75 s taken on the first set.
        let outcome = try QuickSet.complete(setID: sets[1].id, in: ctx, currentTimer: timer, now: t0.addingTimeInterval(75))
        #expect(outcome == .completed(nil))
        #expect(sets[0].restTakenSeconds == 75)
        #expect(sets[1].weight == 100 && sets[1].reps == 6)
        #expect(QuickSet.nextUnchecked(in: w) == nil)
    }

    /// Done during a running rest: exactly the next set, planned values, on disk at once, and its own rest starts. A
    /// second quick tap logs nothing, whether it carries the same set or (card redrawn in between) the one after.
    @Test(arguments: [false, true]) func lockScreenDoneDuringRestLogsOneSet(cardRedrawn: Bool) throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        finished(ctx, ex, "2026-12-01 19:00:00", [(80, 10), (90, 9), (95, 8)])
        let w = active(ctx, ex, count: 3)
        let sets = w.sortedEntries[0].sortedSets
        try ctx.save()
        let t0 = at("2026-12-09 19:05:00")
        guard case .completed(let rest?) = try QuickSet.complete(setID: sets[0].id, in: ctx, currentTimer: nil, now: t0) else {
            Issue.record("no timer"); return
        }
        let tap = t0.addingTimeInterval(30) // 60 s of the rest left
        guard case .completed(let next?) = try QuickSet.completeFromLockScreen(setID: sets[1].id, in: ctx, currentTimer: rest, now: tap) else {
            Issue.record("no timer"); return
        }
        #expect(next.setID == sets[1].id && next.endsAt == tap.addingTimeInterval(90))
        let second = try QuickSet.completeFromLockScreen(setID: sets[cardRedrawn ? 2 : 1].id, in: ctx, currentTimer: next,
                                                         now: tap.addingTimeInterval(0.6))
        #expect(second == .alreadyCompleted)

        // What is on disk (a fresh context, nothing saved by the test).
        let saved = try #require(QuickSet.activeWorkout(in: ModelContext(ctx.container))).sortedEntries[0].sortedSets
        #expect(saved.map(\.isCompleted) == [true, true, false])
        #expect(saved[1].weight == 90 && saved[1].reps == 9 && saved[1].completedAt == tap)
        #expect(saved[0].restTakenSeconds == 30 && saved[1].restTakenSeconds == nil)
        #expect(saved[2].weight == nil && saved[2].reps == nil)

        // A real next set, later, still goes through.
        guard case .completed = try QuickSet.completeFromLockScreen(setID: sets[2].id, in: ctx, currentTimer: next, now: tap.addingTimeInterval(40)) else {
            Issue.record("third set refused"); return
        }
    }

    /// Done from the lock screen long after the rest ran out records the planned rest, not the idle time.
    @Test func expiredRestRecordsPlannedTotal() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
        ctx.insert(ex)
        let w = active(ctx, ex, count: 3)
        let sets = w.sortedEntries[0].sortedSets
        try ctx.save()
        let t0 = at("2026-12-09 19:05:00")
        guard case .completed(let timer?) = try QuickSet.complete(setID: sets[0].id, in: ctx, currentTimer: nil, now: t0) else {
            Issue.record("no timer"); return
        }
        _ = try QuickSet.complete(setID: sets[1].id, in: ctx, currentTimer: timer, now: t0.addingTimeInterval(600))
        #expect(sets[0].restTakenSeconds == 90)
        #expect(QuickSet.restTaken(timer, now: t0.addingTimeInterval(40)) == 40)
    }

    @Test func templateValuesWinOverHistory() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        finished(ctx, ex, "2026-12-01 19:00:00", [(80, 10)])
        let t = WorkoutTemplate(name: "Chest Press Machine")
        ctx.insert(t)
        let te = TemplateExercise(order: 0, exercise: ex)
        t.exercises.append(te)
        te.sets.append(TemplateSet(order: 0, weight: 95, reps: 7, restSeconds: 90))
        let w = active(ctx, ex, count: 2, templateID: t.id)
        let first = w.sortedEntries[0].sortedSets[0]
        first.templateSetID = te.sets[0].uid // started from that template set
        try ctx.save()
        _ = try QuickSet.complete(setID: first.id, in: ctx, currentTimer: nil)
        #expect(first.weight == 95 && first.reps == 7)
    }

    @Test func notFoundWhenNoActiveWorkoutOrUnknownSet() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Row", category: .cable, bodyPart: .back)
        ctx.insert(ex)
        let done = finished(ctx, ex, "2026-12-01 19:00:00", [(80, 10)])
        try ctx.save()
        let setID = done.entries[0].sets[0].id
        #expect(try QuickSet.complete(setID: setID, in: ctx, currentTimer: nil) == .notFound) // finished workout's set
        _ = active(ctx, ex, count: 1)
        try ctx.save()
        #expect(try QuickSet.complete(setID: UUID(), in: ctx, currentTimer: nil) == .notFound)
    }

    @Test func progressCountsSetsAndNamesNextSet() throws {
        let ctx = try makeContext()
        let ex = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        ctx.insert(ex)
        finished(ctx, ex, "2026-12-01 19:00:00", [(80, 10), (90, 9), (90, 8), (90, 8)])
        let w = active(ctx, ex, count: 4)
        try ctx.save()
        let sets = w.sortedEntries[0].sortedSets
        sets[0].completedAt = Date()
        sets[1].completedAt = Date()
        let p = QuickSet.progress(of: w, in: ctx)
        #expect(p.setsDone == 2 && p.setsTotal == 4)
        #expect(p.nextSetID == sets[2].id)
        #expect(p.nextExercise == "Chest Press (Machine)")
        #expect(p.nextSetText == "90 lb x 8 (set 3 of 4)")
        #expect(QuickSet.activeWorkout(in: ctx)?.id == w.id)
    }

    /// Pass 8: the Live Activity names the exercise being done, followed across two exercises as sets are ticked.
    @Test func currentExerciseFollowsTicksAcrossTwoExercises() throws {
        let ctx = try makeContext()
        let press = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let curl = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
        ctx.insert(press); ctx.insert(curl)
        let w = Workout(name: "Evening", startedAt: at("2026-12-09 19:00:00"))
        ctx.insert(w)
        for (order, ex) in [press, curl].enumerated() {
            let e = WorkoutExercise(order: order, exercise: ex)
            w.entries.append(e)
            for i in 0..<2 { e.sets.append(SetEntry(order: i, restSeconds: 90)) }
        }
        try ctx.save()
        let a = w.sortedEntries[0].sortedSets, b = w.sortedEntries[1].sortedSets
        var now = at("2026-12-09 19:01:00")
        func current(_ timer: RestTimerState?) -> String { QuickSet.progress(of: w, in: ctx, timer: timer, now: now).currentExercise }

        #expect(current(nil) == "Chest Press (Machine)") // nothing ticked: the first exercise
        guard case .completed(let t1?) = try QuickSet.complete(setID: a[0].id, in: ctx, currentTimer: nil, now: now) else {
            Issue.record("no timer"); return
        }
        #expect(current(t1) == "Chest Press (Machine)")
        // Last set of the press: while resting it is still the press, although the next set is the curl's.
        now += 30
        guard case .completed(let t2?) = try QuickSet.complete(setID: a[1].id, in: ctx, currentTimer: t1, now: now) else {
            Issue.record("no timer"); return
        }
        #expect(QuickSet.progress(of: w, in: ctx, timer: t2, now: now).nextExercise == "Leg Curl")
        #expect(current(t2) == "Chest Press (Machine)")
        #expect(current(t2.paused(at: now + 10)) == "Chest Press (Machine)") // paused rest still counts
        now += 120 // rest over: on to the curl
        #expect(current(t2) == "Leg Curl")
        #expect(current(nil) == "Leg Curl")
        guard case .completed(let t3?) = try QuickSet.complete(setID: b[0].id, in: ctx, currentTimer: t2, now: now) else {
            Issue.record("no timer"); return
        }
        #expect(current(t3) == "Leg Curl")
        // All done, rest over: the exercise ticked last, not the first one.
        now += 30
        _ = try QuickSet.complete(setID: b[1].id, in: ctx, currentTimer: t3, now: now)
        now += 300
        #expect(QuickSet.nextUnchecked(in: w) == nil)
        #expect(current(nil) == "Leg Curl")
    }
}

@Suite struct RestNoticeTests {
    private func state(_ next: String, number: Int? = nil, endsIn: TimeInterval = 90) -> RestTimerState {
        .start(seconds: endsIn, now: at("2026-12-09 19:00:00"), setID: UUID(), exerciseName: "Chest Press (Machine)",
               nextSetText: next, nextSetNumber: number, setCount: number == nil ? nil : 4)
    }

    /// Same words as the watch's own alert (`restNotificationCarriesItsButtonsAndIds` in WatchRestTests).
    @Test func bodyWording() {
        func body(_ text: String, _ exercise: String, id: UUID? = UUID()) -> String {
            RestNotice.body(for: WorkoutProgress(workoutID: UUID(), name: "W", startedAt: .now, setsDone: 1, setsTotal: 4,
                                                 nextSetID: id, nextExercise: exercise, nextSetText: text))
        }
        #expect(body("90 lb x 8 (set 3 of 4)", "Chest Press (Machine)") == "90 lb × 8, set 3 of 4\nChest Press (Machine)")
        #expect(body("8 reps (set 1 of 3)", "Pull Up") == "8 reps, set 1 of 3\nPull Up")
        #expect(body("- (set 1 of 3)", "Leg Curl") == "-, set 1 of 3\nLeg Curl")
        #expect(body("", "", id: nil) == "Last set done")
    }

    @Test func fireDateOnlyWhileRunning() {
        let s = state("x", endsIn: 90)
        let start = at("2026-12-09 19:00:00")
        #expect(RestNotice.fireDate(for: s, now: start) == start.addingTimeInterval(90))
        #expect(RestNotice.fireDate(for: s.adjusted(by: 15, now: start), now: start) == start.addingTimeInterval(105))
        #expect(RestNotice.fireDate(for: s.paused(at: start), now: start) == nil)
        #expect(RestNotice.fireDate(for: s.paused(at: start).resumed(at: start.addingTimeInterval(10)), now: start.addingTimeInterval(10))
                == start.addingTimeInterval(100))
        #expect(RestNotice.fireDate(for: s, now: start.addingTimeInterval(90)) == nil)
        #expect(RestNotice.fireDate(for: nil) == nil)
        // Same end date twice = same identifier and same fire date, so the second schedule replaces the first.
        #expect(RestNotice.fireDate(for: s, now: start) == RestNotice.fireDate(for: s, now: start.addingTimeInterval(1)))
    }
}

@Suite struct WidgetDataTests {
    @Test func weekStreakLastDayAndCalendar() throws {
        let ctx = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let curl = Exercise(name: "Leg Curl", category: .machine, bodyPart: .legs)
        ctx.insert(chest); ctx.insert(curl)
        // Week of Mon Nov 30: two gym days. Week of Mon Dec 7: Tue + Wed (two workouts on Wed).
        let all = [
            finished(ctx, chest, "2026-11-30 19:00:00", [(80, 10)]),
            finished(ctx, chest, "2026-12-03 19:00:00", [(80, 10)]),
            finished(ctx, chest, "2026-12-08 19:00:00", [(80, 10)]),
            finished(ctx, chest, "2026-12-09 19:00:00", [(90, 8), (90, 8)]),
            finished(ctx, curl, "2026-12-09 19:15:00", [(100, 10)], minutes: 12),
        ]
        let active = Workout(name: "Ignored", startedAt: at("2026-12-10 08:00:00"))
        ctx.insert(active)
        let old = WorkoutTemplate(name: "Old", lastPerformedAt: at("2026-10-01 10:00:00"))
        let never = WorkoutTemplate(name: "Never")
        let recent = WorkoutTemplate(name: "Recent", lastPerformedAt: at("2026-12-09 19:00:00"))
        [old, never, recent].forEach(ctx.insert)
        try ctx.save()

        let s = WidgetData.snapshot(workouts: all + [active], templates: [recent, old, never], weeklyGoal: 4,
                                    now: at("2026-12-10 12:00:00"), calendar: nyCal)
        #expect(s.daysThisWeek == 2)
        #expect(s.weekStreak == 2)
        #expect(s.weeklyGoal == 4)
        #expect(s.lastWorkoutName == "Leg Curl")
        #expect(s.lastDay?.workoutNames == ["Chest Press (Machine)", "Leg Curl"])
        #expect(s.lastDay?.volume == 2440.0)
        #expect(s.lastDay?.duration == 1320.0) // time trained: 10 + 12 min (not the 19:00-19:27 span)
        #expect(s.upNext.map(\.name) == ["Never", "Old"])
        #expect(s.workoutDaysInMonth == [3, 8, 9])
        #expect(s.monthStart == at("2026-12-01 00:00:00"))
    }

    @Test func emptyStore() {
        let s = WidgetData.snapshot(workouts: [], templates: [], weeklyGoal: 0, now: at("2026-12-10 12:00:00"), calendar: nyCal)
        #expect(s.daysThisWeek == 0 && s.weekStreak == 0 && s.lastDay == nil && s.upNext.isEmpty)
        #expect(s.weeklyGoal == 1) // never divide by zero in the ring
    }
}
