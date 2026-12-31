import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Pause a workout, do another, come back to it (or finish it without resuming).
@Suite struct WorkoutPauseTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    struct Fixture {
        let context: ModelContext
        let chest: Exercise
        let template: WorkoutTemplate
    }

    /// Chest Press template 80x10, 90x8, 90x8 and one finished workout of it a week earlier (90x9, 90x9, 90x9).
    func fixture() throws -> Fixture {
        let context = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        context.insert(chest)
        let template = WorkoutTemplate(name: "Chest Press Machine")
        context.insert(template)
        let te = TemplateExercise(order: 0, exercise: chest)
        template.exercises.append(te)
        for (i, v) in [(80.0, 10), (90, 8), (90, 8)].enumerated() {
            te.sets.append(TemplateSet(order: i, weight: v.0, reps: v.1, restSeconds: 90))
        }
        let past = Workout(name: "Chest Press Machine", startedAt: at(-7 * 24 * 60), endedAt: at(-7 * 24 * 60 + 20))
        context.insert(past)
        let pe = WorkoutExercise(order: 0, exercise: chest)
        past.entries.append(pe)
        for i in 0..<3 { pe.sets.append(SetEntry(order: i, weight: 90, reps: 9, completedAt: past.startedAt)) }
        try context.save()
        return Fixture(context: context, chest: chest, template: template)
    }

    func start(_ f: Fixture, at date: Date) -> Workout {
        let w = Workout(name: f.template.name, startedAt: date, templateID: f.template.id)
        f.context.insert(w)
        TemplateMerge.populate(w, from: f.template)
        return w
    }

    // MARK: Duration maths

    @Test func durationExcludesPausedTimeAcrossRounds() {
        let w = Workout(name: "W", startedAt: at(0))
        #expect(w.duration(now: at(10)) == 600)
        #expect(WorkoutPause.pause(w, now: at(10)))
        // While paused the clock stands still at the pause, whatever "now" is (survives app kill: dates only).
        #expect(w.duration(now: at(55)) == 600)
        #expect(WorkoutPause.resume(w, now: at(40)))
        #expect(w.pausedSeconds == 1800 && w.pausedAt == nil)
        #expect(w.duration(now: at(45)) == 900)
        #expect(w.clockStart(now: at(45)) == at(30))
        WorkoutPause.pause(w, now: at(50))
        WorkoutPause.resume(w, now: at(60))
        #expect(w.pausedSeconds == 2400)
        #expect(w.duration(now: at(70)) == 1800)
    }

    @Test func pauseAndResumeAreIdempotent() {
        let w = Workout(name: "W", startedAt: at(0))
        #expect(WorkoutPause.pause(w, now: at(10)))
        #expect(!WorkoutPause.pause(w, now: at(20)))       // second pause keeps the first pause time
        #expect(w.pausedAt == at(10))
        #expect(WorkoutPause.resume(w, now: at(30)))
        #expect(!WorkoutPause.resume(w, now: at(50)))      // second resume adds nothing
        #expect(w.pausedSeconds == 1200)
        w.endedAt = at(60)
        #expect(!WorkoutPause.pause(w, now: at(70)))       // finished workouts never pause
        #expect(w.isActive == false && w.isPaused == false)
    }

    @Test func finishWhilePausedEndsAtThePause() {
        let w = Workout(name: "W", startedAt: at(0))
        WorkoutPause.pause(w, now: at(12))
        #expect(WorkoutPause.finishEnd(for: w, planned: at(30), now: at(90)) == at(12))
        w.endedAt = WorkoutPause.finishEnd(for: w, planned: nil, now: at(90))
        w.pausedAt = nil
        #expect(w.duration(now: at(500)) == 720)
        // Active workout: planned end, else now.
        let a = Workout(name: "A", startedAt: at(0))
        #expect(WorkoutPause.finishEnd(for: a, planned: at(30), now: at(90)) == at(30))
        #expect(WorkoutPause.finishEnd(for: a, planned: nil, now: at(90)) == at(90))
        #expect(WorkoutPause.finishEnd(for: a, planned: nil, now: at(-5)) == at(0))
    }

    // MARK: Paused workouts stay out of every finished-only view

    @Test func pausedWorkoutIsIgnoredByHistoryStatsPreviousAndPRs() throws {
        let f = try fixture()
        let paused = start(f, at: at(0))
        for s in paused.entries[0].sets { s.weight = 200; s.reps = 12; s.completedAt = at(1) }
        WorkoutPause.pause(paused, now: at(5))
        try f.context.save()

        // History list / calendar / exporter / profile all fetch `endedAt != nil`.
        let finished = try f.context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))
        #expect(finished.count == 1)
        #expect(try !StrongCSVExporter.export(context: f.context).contains("200"))
        let all = try f.context.fetch(FetchDescriptor<Workout>())
        #expect(ProfileStats.totals(all).workouts == 1)
        #expect(WidgetData.snapshot(workouts: all, templates: [f.template], weeklyGoal: 3, now: at(10)).lastWorkoutDate
                == at(-7 * 24 * 60 + 20))
        // "Previous" for a new workout is last week's 90x9, not the paused 200x12.
        let other = start(f, at: at(10))
        #expect(Stats.previousSets(for: f.chest, excluding: other).map(\.reps) == [9, 9, 9])
        // PRs and records ignore it.
        try Stats.recomputePRs(in: f.context)
        #expect(paused.entries[0].sets.allSatisfy { !$0.isPR })
        #expect(Stats.records(for: f.chest).maxWeight == 90)
        #expect(Stats.history(for: f.chest).count == 1)
    }

    // MARK: Invariants

    @Test func twoPausedAndOneActive() throws {
        let f = try fixture()
        let a = start(f, at: at(0))
        WorkoutPause.pause(a, now: at(5))
        let b = start(f, at: at(6))
        WorkoutPause.pause(b, now: at(9))
        let c = start(f, at: at(10))
        try f.context.save()

        #expect(QuickSet.activeWorkout(in: f.context)?.id == c.id)
        #expect(WorkoutPause.pausedWorkouts(in: f.context).map(\.id) == [b.id, a.id]) // most recently paused first
        #expect(WorkoutPause.enforceSingleActive(in: f.context) == 0)
        #expect(c.isActive && a.isPaused && b.isPaused)

        // Repair: two active (should never happen) -> the newest stays active, the other is paused.
        WorkoutPause.resume(a, now: at(12))
        #expect(WorkoutPause.enforceSingleActive(in: f.context) == 1)
        try f.context.save()
        #expect(c.isActive && a.isPaused && a.pausedAt == at(12)) // its last activity (the resume), not launch
        #expect(QuickSet.activeWorkout(in: f.context)?.id == c.id)
    }

    /// Repair of a forgotten one: sets ticked, a break of hours, one more set: paused before the break, like Finish ends it.
    @Test func repairPausesAForgottenWorkoutBeforeItsBreak() throws {
        let f = try fixture()
        let old = start(f, at: at(0))
        let sets = old.entries[0].sortedSets
        sets[0].completedAt = at(5)
        sets[1].completedAt = at(10)
        sets[2].completedAt = at(10 + 2 * 24 * 60)
        let newer = start(f, at: at(20))
        try f.context.save()
        #expect(WorkoutPause.enforceSingleActive(in: f.context, now: at(3 * 24 * 60)) == 1)
        #expect(newer.isActive && old.pausedAt == at(10))
    }

    @Test func setsText() throws {
        let f = try fixture()
        let w = start(f, at: at(0))
        w.entries[0].sortedSets[0].completedAt = at(1)
        #expect(WorkoutPause.setsText(w) == "1 of 3 sets")
    }

    // MARK: Commands for a paused workout

    @Test func lockScreenDoneForPausedWorkoutIsIgnored() throws {
        let f = try fixture()
        let w = start(f, at: at(0))
        WorkoutPause.pause(w, now: at(5))
        try f.context.save()
        let set = w.entries[0].sortedSets[0]
        let outcome = try QuickSet.complete(setID: set.id, in: f.context, currentTimer: nil, now: at(6))
        #expect(outcome == .notFound)
        #expect(set.completedAt == nil && set.weight == nil)
        #expect(QuickSet.activeWorkout(in: f.context) == nil)
    }

    @Test func watchCommandForPausedWorkoutDoesNotApply() {
        let pausedID = UUID()
        // The phone passes the ACTIVE workout's id; while paused that is nil (or another workout).
        let complete = WatchCommand(.completeSet(workoutID: pausedID, setID: UUID(), weight: 90, reps: 8))
        #expect(!complete.applies(toWorkout: nil, rest: nil))
        #expect(!complete.applies(toWorkout: UUID(), rest: nil))
        let finish = WatchCommand(.finish(workoutID: pausedID, discardUnfinished: true))
        #expect(!finish.applies(toWorkout: nil, rest: nil))
    }

    // MARK: Merge after pause/resume

    @Test func mergeStillByOriginAfterPauseAndResume() throws {
        let f = try fixture()
        let w = start(f, at: at(0))
        let originIDs = w.entries[0].sortedSets.map(\.templateSetID)
        let sets = w.entries[0].sortedSets
        sets[0].weight = 85; sets[0].reps = 10; sets[0].completedAt = at(1)
        WorkoutPause.pause(w, now: at(2))
        // Another workout in between, finished.
        let other = start(f, at: at(3))
        other.entries[0].sortedSets.forEach { $0.completedAt = at(4) }
        other.endedAt = at(5)
        try f.context.save()
        WorkoutPause.resume(w, now: at(20))
        #expect(w.entries[0].sortedSets.map(\.templateSetID) == originIDs)
        #expect(sets[0].weight == 85 && sets[0].completedAt == at(1))
        sets[2].weight = 95; sets[2].reps = 7; sets[2].completedAt = at(21)
        TemplateMerge.discardUnfinished(w, in: f.context)
        w.endedAt = at(22)
        TemplateMerge.mergeIntoTemplate(w, into: f.template)
        let values = f.template.sortedExercises[0].sortedSets.map { "\(Fmt.plain($0.weight ?? 0))x\($0.reps ?? 0)" }
        #expect(values == ["85x10", "90x8", "95x7"]) // middle set untouched: matched by origin, not position
        #expect(w.duration() == 22 * 60 - 18 * 60)
    }
}
