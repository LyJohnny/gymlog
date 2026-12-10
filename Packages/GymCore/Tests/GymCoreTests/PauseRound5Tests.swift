import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Verifier round 5 on pause/resume: each test is the verifier's repro.
@Suite struct PauseRound5Tests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000) // any fixed instant
    func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    // MARK: 1. Watch Health sessions never overlap and never contain paused time

    /// Phone-side snapshot at a moment (what PhoneWatchBridge sends).
    func snapshot(active: Workout?, paused: [Workout]) -> WatchSnapshot {
        WatchSnapshot(active: active.map {
            .init(id: $0.id, name: $0.name, startedAt: $0.startedAt, exercises: [],
                  stretchStart: $0.resumedAt ?? $0.startedAt, lastPausedAt: WorkoutPause.lastPauseStart($0))
        }, paused: paused.compactMap { w in w.pausedAt.map { .init(id: w.id, pausedAt: $0) } })
    }

    /// Runs the watch's plan over a sequence of (time it sees the snapshot, snapshot) and returns the saved sessions.
    func sessions(_ seen: [(Date, WatchSnapshot)]) -> [(id: UUID, start: Date, end: Date)] {
        var running: HealthStretch?, runningStartAt: Date?
        var saved: [(id: UUID, start: Date, end: Date)] = []
        for (now, snap) in seen {
            guard let step = HealthSessionPlan.step(running: running, snapshot: snap, now: now) else { continue }
            if let end = step.endAt, let r = running, let s = runningStartAt { saved.append((r.id, s, end)) }
            running = step.start
            runningStartAt = step.startAt
        }
        return saved
    }

    /// No two sessions overlap, and none of a workout's own pauses lies inside its sessions.
    func assertNoOverlapNoPause(_ saved: [(id: UUID, start: Date, end: Date)], pauses: [(UUID, Date, Date)]) {
        let sorted = saved.sorted { $0.start < $1.start }
        for (a, b) in zip(sorted, sorted.dropFirst()) { #expect(a.end <= b.start, "overlap \(a) \(b)") }
        for s in saved { for p in pauses where p.0 == s.id { #expect(s.end <= p.1 || s.start >= p.2, "pause inside \(s)") } }
    }

    @Test func healthSessionsForTheVerifierRepro() {
        // A 10:00, pause 10:10, B 10:12-10:38, resume A 10:40, finish A 11:00 (minutes from t0 = 10:00).
        let a = Workout(name: "A", startedAt: at(0))
        let b = Workout(name: "B", startedAt: at(12))
        var seen: [(Date, WatchSnapshot)] = [(at(0), snapshot(active: a, paused: []))]
        WorkoutPause.pause(a, now: at(10))
        seen.append((at(11), snapshot(active: nil, paused: [a]))) // delivered a minute late
        seen.append((at(12), snapshot(active: b, paused: [a])))
        b.endedAt = at(38)
        seen.append((at(38), snapshot(active: nil, paused: [a])))
        WorkoutPause.resume(a, now: at(40))
        seen.append((at(40), snapshot(active: a, paused: [])))
        a.endedAt = at(60)
        seen.append((at(60), snapshot(active: nil, paused: [])))

        let saved = sessions(seen)
        #expect(saved.map { [$0.start, $0.end] } == [[at(0), at(10)], [at(12), at(38)], [at(40), at(60)]])
        assertNoOverlapNoPause(saved, pauses: [(a.id, at(10), at(40))])
    }

    @Test func healthSessionsWhenTheWatchMissedSnapshots() {
        // Application context is latest-wins: the watch may never see the paused or the B snapshots.
        let a = Workout(name: "A", startedAt: at(0))
        let b = Workout(name: "B", startedAt: at(12))
        var seen: [(Date, WatchSnapshot)] = [(at(0), snapshot(active: a, paused: []))]
        WorkoutPause.pause(a, now: at(10))
        seen.append((at(13), snapshot(active: b, paused: [a]))) // missed the paused one: A still ends at 10:10
        b.endedAt = at(38)
        WorkoutPause.resume(a, now: at(40))
        seen.append((at(41), snapshot(active: a, paused: []))) // missed B's finish
        a.endedAt = at(60)
        seen.append((at(61), snapshot(active: nil, paused: [])))
        let saved = sessions(seen)
        // B's finish was never seen, so B's session runs until A's second stretch begins (41): later, never overlapping.
        #expect(saved.map { [$0.start, $0.end] } == [[at(0), at(10)], [at(12), at(41)], [at(41), at(61)]])
        #expect(saved.first?.end == at(10))
        assertNoOverlapNoPause(saved, pauses: [(a.id, at(10), at(40))])

        // Missed everything between A's first stretch and its second: still ends at its last pause.
        let c = Workout(name: "C", startedAt: at(100))
        WorkoutPause.pause(c, now: at(110))
        WorkoutPause.resume(c, now: at(140))
        let cs = sessions([(at(100), WatchSnapshot(active: .init(id: c.id, name: "C", startedAt: at(100), exercises: []))),
                           (at(141), snapshot(active: c, paused: [])), (at(150), snapshot(active: nil, paused: []))])
        #expect(cs.map { [$0.start, $0.end] } == [[at(100), at(110)], [at(140), at(150)]])
    }

    @Test func healthSessionStartIsCappedAndNothingToDoWhenUnchanged() {
        let a = Workout(name: "A", startedAt: at(0))
        let snap = snapshot(active: a, paused: [])
        let step = HealthSessionPlan.step(running: nil, snapshot: snap, now: at(5 * 60))
        #expect(step?.startAt == at(2 * 60)) // at most 3 h back
        #expect(HealthSessionPlan.step(running: step?.start, snapshot: snap, now: at(5 * 60 + 1)) == nil)
        // Old phones send no stretchStart: the workout start is used.
        let old = WatchSnapshot(active: .init(id: a.id, name: "A", startedAt: at(0), exercises: []))
        #expect(HealthSessionPlan.target(old)?.start == at(0))
    }

    // MARK: 2. Launch repair pauses at the last activity

    @Test func strayActivePausedAtItsLastActivity() throws {
        let context = try makeContext()
        let now = Date()
        let stray = Workout(name: "Stray", startedAt: now.addingTimeInterval(-5 * 86_400))
        context.insert(stray)
        let e = WorkoutExercise(order: 0, exercise: nil)
        stray.entries.append(e)
        e.sets.append(SetEntry(order: 0, weight: 90, reps: 8, completedAt: stray.startedAt.addingTimeInterval(300)))
        e.sets.append(SetEntry(order: 1))
        let current = Workout(name: "Current", startedAt: now.addingTimeInterval(-600))
        context.insert(current)
        try context.save()

        #expect(WorkoutPause.enforceSingleActive(in: context) == 1)
        #expect(stray.isPaused && current.isActive)
        #expect(stray.pausedAt == stray.startedAt.addingTimeInterval(300))
        #expect(stray.duration(now: now) == 300) // not 120 h
        // No sets checked: paused at its start (0 s), never at launch.
        let empty = Workout(name: "Empty", startedAt: now.addingTimeInterval(-86_400))
        context.insert(empty)
        WorkoutPause.resume(stray, now: now) // two more active: Current (newest) stays
        #expect(WorkoutPause.enforceSingleActive(in: context) == 2)
        #expect(empty.pausedAt == empty.startedAt && stray.pausedAt == now)
    }

    // MARK: 3. Finishing an older paused workout never rolls the template back

    @Test func olderPausedWorkoutDoesNotRollTemplateBack() throws {
        let context = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        context.insert(chest)
        let t = WorkoutTemplate(name: "T")
        context.insert(t)
        let te = TemplateExercise(order: 0, exercise: chest)
        t.exercises.append(te)
        te.sets.append(TemplateSet(order: 0, weight: 80, reps: 10))
        let monday = at(0), tuesday = at(24 * 60), thursday = at(3 * 24 * 60)

        // A started Monday, paused Monday.
        let a = Workout(name: "T", startedAt: monday, templateID: t.id)
        context.insert(a)
        TemplateMerge.populate(a, from: t)
        a.entries[0].sets[0].weight = 85; a.entries[0].sets[0].reps = 10; a.entries[0].sets[0].completedAt = monday
        WorkoutPause.pause(a, now: monday.addingTimeInterval(600))
        // B Tuesday, finished, merged (the newest values).
        let b = Workout(name: "T", startedAt: tuesday, templateID: t.id)
        context.insert(b)
        TemplateMerge.populate(b, from: t)
        b.entries[0].sets[0].weight = 100; b.entries[0].sets[0].reps = 8; b.entries[0].sets[0].completedAt = tuesday
        b.endedAt = tuesday.addingTimeInterval(1200)
        #expect(!WorkoutPause.templateIsNewer(t, than: b))
        WorkoutPause.recordPerformed(b, in: t)
        TemplateMerge.mergeIntoTemplate(b, into: t)
        // A finished Thursday while paused: ends Monday at its pause.
        a.endedAt = WorkoutPause.finishEnd(for: a, planned: nil, now: thursday)
        a.pausedAt = nil
        #expect(WorkoutPause.templateIsNewer(t, than: a)) // -> the session skips the automatic merge
        WorkoutPause.recordPerformed(a, in: t)
        #expect(t.lastPerformedAt == tuesday)
        #expect(t.sortedExercises[0].sortedSets[0].weight == 100)

        // Resumed and finished after B instead: A ended last, so its values are the newest and it merges.
        let c = Workout(name: "T", startedAt: monday, templateID: t.id)
        c.endedAt = thursday
        #expect(!WorkoutPause.templateIsNewer(t, than: c))
        WorkoutPause.recordPerformed(c, in: t)
        #expect(t.lastPerformedAt == tuesday) // still never backwards (C started Monday)
    }

    // MARK: 4. Edited start/end vs paused time

    @Test func startMovedIntoAPauseClampsThePausedTime() {
        let w = Workout(name: "W", startedAt: at(0))
        WorkoutPause.pause(w, now: at(10))
        WorkoutPause.resume(w, now: at(20))
        #expect(w.duration(now: at(25)) == 15 * 60)
        w.startedAt = at(15) // Adjust Start/End Time, into the pause
        #expect(w.duration(now: at(25)) == 5 * 60) // 0:15-0:25 minus the 5 min of the pause inside it; was 0
        w.startedAt = at(22) // after the pause: none of it counts
        #expect(w.duration(now: at(25)) == 3 * 60)
        // Never more than end - start, never negative.
        w.startedAt = at(0)
        w.endedAt = at(12)
        #expect(w.duration() == 10 * 60)
        // Workouts paused before spans existed: total clamped to the window.
        let legacy = Workout(name: "L", startedAt: at(0), endedAt: at(5))
        legacy.pausedSeconds = 3600
        #expect(legacy.duration() == 0)
    }

    @Test func plannedEndIsKeptAsThePauseMoment() {
        #expect(WorkoutPause.pauseMoment(planned: at(30), now: at(45)) == at(30))
        #expect(WorkoutPause.pauseMoment(planned: at(50), now: at(45)) == at(45)) // future planned end: now
        #expect(WorkoutPause.pauseMoment(planned: nil, now: at(45)) == at(45))
        let w = Workout(name: "W", startedAt: at(0))
        WorkoutPause.pause(w, now: WorkoutPause.pauseMoment(planned: at(30), now: at(45)))
        #expect(WorkoutPause.finishEnd(for: w, planned: nil, now: at(90)) == at(30))
    }

    @Test func editedTimesReplaceRecordedPauses() {
        let w = Workout(name: "W", startedAt: at(0))
        WorkoutPause.pause(w, now: at(30))
        WorkoutPause.resume(w, now: at(150)) // 2 h pause
        w.endedAt = at(160)
        #expect(w.duration() == 40 * 60)
        // History editor: 1:00-2:30 -> 90 min, not 0.
        w.resetPausedTime(forEditedStart: at(60), end: at(150))
        #expect(w.duration() == 90 * 60)
        #expect(w.pauseSpans == nil && w.pausedSeconds == nil)
    }

    // MARK: 5. "Today" counts workouts that ended today

    @Test func todayIncludesWorkoutsEndedTodayThatStartedEarlier() throws {
        let context = try makeContext()
        let today = Calendar.current.startOfDay(for: Date())
        let resumed = Workout(name: "Resumed", startedAt: today.addingTimeInterval(-3 * 86_400), endedAt: today.addingTimeInterval(60))
        let yesterday = Workout(name: "Yesterday", startedAt: today.addingTimeInterval(-86_400), endedAt: today.addingTimeInterval(-80_000))
        let paused = Workout(name: "Paused", startedAt: today.addingTimeInterval(30))
        paused.pausedAt = today.addingTimeInterval(90)
        [resumed, yesterday, paused].forEach(context.insert)
        try context.save()
        let names = try context.fetch(FetchDescriptor(predicate: WorkoutPause.finished(endedSince: today))).map(\.name)
        #expect(names == ["Resumed"])
    }

    // MARK: 6. A gym visit's active time

    @Test func visitActiveTimeLeavesOutPausesAndGaps() {
        let a = Workout(name: "A", startedAt: at(0))
        WorkoutPause.pause(a, now: at(10))
        WorkoutPause.resume(a, now: at(40))
        a.endedAt = at(60)
        let b = Workout(name: "B", startedAt: at(12), endedAt: at(38))
        #expect(WorkoutPause.activeTime(of: [a, b]) == TimeInterval(56 * 60)) // the span 10:00-11:00 would say 60
        let snap = WidgetData.snapshot(workouts: [a, b], templates: [], weeklyGoal: 3, now: at(70))
        #expect(snap.lastDay?.duration == TimeInterval(56 * 60))
    }

    // MARK: 7. The session's finish path (WorkoutFinish.close, called by WorkoutSession.finish)

    func templated() throws -> (ModelContext, WorkoutTemplate) {
        let context = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        context.insert(chest)
        let t = WorkoutTemplate(name: "T")
        context.insert(t)
        let te = TemplateExercise(order: 0, exercise: chest)
        t.exercises.append(te)
        te.sets.append(TemplateSet(order: 0, weight: 80, reps: 10))
        return (context, t)
    }

    func workout(_ t: WorkoutTemplate, _ context: ModelContext, start: Date, weight: Double) -> Workout {
        let w = Workout(name: t.name, startedAt: start, templateID: t.id)
        context.insert(w)
        TemplateMerge.populate(w, from: t)
        let s = w.entries[0].sets[0]
        s.weight = weight; s.reps = 10; s.completedAt = start.addingTimeInterval(60)
        return w
    }

    @Test func sessionFinishOfAPausedWorkoutEndsAtThePauseAndMerges() throws {
        let (context, t) = try templated()
        let w = workout(t, context, start: at(0), weight: 85)
        WorkoutPause.pause(w, now: at(10))
        let end = WorkoutPause.finishEnd(for: w, planned: at(30), now: at(600)) // planned end ignored while paused
        let outcome = WorkoutFinish.close(w, at: end, template: t, alwaysUpdateTemplate: true)
        #expect(w.endedAt == at(10) && w.pausedAt == nil && !w.isPaused && !w.isActive)
        #expect(w.duration() == 600)
        #expect(outcome == .init(wouldUpdateTemplate: true, templateUpdated: true))
        #expect(t.sortedExercises[0].sortedSets[0].weight == 85 && t.lastPerformedAt == at(0))
        // Finishing twice: the session's guard (endedAt != nil) stops it; close itself changes nothing new.
        let again = WorkoutFinish.close(w, at: at(700), template: t, alwaysUpdateTemplate: true)
        #expect(again.templateUpdated == false)
    }

    @Test func sessionFinishOfAnOlderPausedWorkoutSkipsTheAutomaticMerge() throws {
        let (context, t) = try templated()
        let a = workout(t, context, start: at(0), weight: 85)
        WorkoutPause.pause(a, now: at(10))
        let b = workout(t, context, start: at(12), weight: 100)
        _ = WorkoutFinish.close(b, at: at(38), template: t, alwaysUpdateTemplate: true)
        let outcome = WorkoutFinish.close(a, at: WorkoutPause.finishEnd(for: a, planned: nil, now: at(90)),
                                          template: t, alwaysUpdateTemplate: true)
        #expect(outcome == .init(wouldUpdateTemplate: true, templateUpdated: false)) // the prompt may still offer it
        #expect(t.sortedExercises[0].sortedSets[0].weight == 100 && t.lastPerformedAt == at(12))
    }

    @Test func sessionFinishAfterResumeMergesBecauseItEndedLast() throws {
        let (context, t) = try templated()
        let a = workout(t, context, start: at(0), weight: 85)
        WorkoutPause.pause(a, now: at(10))
        let b = workout(t, context, start: at(12), weight: 100)
        _ = WorkoutFinish.close(b, at: at(38), template: t, alwaysUpdateTemplate: true)
        WorkoutPause.resume(a, now: at(40))
        a.entries[0].sets[0].weight = 90
        let outcome = WorkoutFinish.close(a, at: WorkoutPause.finishEnd(for: a, planned: nil, now: at(60)),
                                          template: t, alwaysUpdateTemplate: true)
        #expect(outcome.templateUpdated && t.sortedExercises[0].sortedSets[0].weight == 90)
        #expect(t.lastPerformedAt == at(12)) // never backwards
        #expect(a.duration() == 30 * 60)
    }
}
