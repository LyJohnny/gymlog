import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Verifier round 3: origins must be stable ids, not positions. Each test is the verifier's exact repro.
@Suite struct TemplateOriginTests {
    struct Fixture {
        let context: ModelContext
        let template: WorkoutTemplate
        let chest: Exercise
        let workout: Workout
    }

    /// Template 80x10, 90x7, 90x7, 90x6 and a workout started from it (saved, so QuickSet can find it).
    func fixture(_ values: [(Double, Int)] = [(80, 10), (90, 7), (90, 7), (90, 6)]) throws -> Fixture {
        let context = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        context.insert(chest)
        let template = WorkoutTemplate(name: "Chest Press Machine")
        context.insert(template)
        let te = TemplateExercise(order: 0, exercise: chest)
        template.exercises.append(te)
        for (i, v) in values.enumerated() { te.sets.append(TemplateSet(order: i, weight: v.0, reps: v.1, restSeconds: 100)) }
        let workout = Workout(name: template.name, templateID: template.id)
        context.insert(workout)
        TemplateMerge.populate(workout, from: template)
        try context.save()
        return Fixture(context: context, template: template, chest: chest, workout: workout)
    }

    func values(_ t: WorkoutTemplate) -> [[String]] {
        t.sortedExercises.map { $0.sortedSets.map { "\(Fmt.plain($0.weight ?? 0))x\($0.reps ?? 0)" } }
    }

    func complete(_ set: SetEntry, _ w: Double, _ r: Int) { set.weight = w; set.reps = r; set.completedAt = Date() }

    /// Tick without typing: empty fields take the set's placeholder (same rule as the phone, watch and lock screen).
    func tick(_ set: SetEntry, _ context: ModelContext) {
        let p = QuickSet.placeholder(for: set, in: context)
        if set.weight == nil { set.weight = p.weight }
        if set.reps == nil { set.reps = p.reps }
        set.completedAt = Date()
    }

    /// Finishes `workout` (keeps completed sets) and merges it.
    func finishAndMerge(_ workout: Workout, _ f: Fixture) {
        TemplateMerge.discardUnfinished(workout, in: f.context)
        workout.endedAt = Date()
        TemplateMerge.mergeIntoTemplate(workout, into: f.template)
    }

    /// Round 4: replacing an exercise mid-workout must drop the old exercise's origins, so ticks take the NEW
    /// exercise's last values and the old exercise's template sets are never copied under the new one.
    @Test func replacedExerciseDropsOrigins() throws {
        let f = try fixture([(135, 5), (135, 5)])
        let curl = Exercise(name: "Bicep Curl (Machine)", category: .machine, bodyPart: .arms)
        f.context.insert(curl)
        let past = Workout(name: "Curls", startedAt: Date(timeIntervalSinceNow: -86_400),
                           endedAt: Date(timeIntervalSinceNow: -80_000))
        f.context.insert(past)
        let pe = WorkoutExercise(order: 0, exercise: curl)
        past.entries.append(pe)
        for i in 0..<2 {
            let s = SetEntry(order: i, weight: 40, reps: 12, restSeconds: 100)
            s.completedAt = past.endedAt
            pe.sets.append(s)
        }
        try f.context.save()

        let entry = f.workout.sortedEntries[0]
        TemplateMerge.replaceExercise(entry, with: curl)
        try f.context.save()
        for s in entry.sortedSets { tick(s, f.context) }
        #expect(entry.sortedSets.map { "\(Fmt.plain($0.weight ?? 0))x\($0.reps ?? 0)" } == ["40x12", "40x12"])
        finishAndMerge(f.workout, f)
        #expect(values(f.template) == [["135x5", "135x5"]])
    }

    /// P1-a: Perform Again on an old imported workout (no origins) must not guess origins by position.
    @Test func performAgainOnLegacyWorkoutLeavesTemplateAlone() throws {
        let f = try fixture()
        f.context.delete(f.workout)
        let past = Workout(name: f.template.name, startedAt: Date(timeIntervalSinceNow: -86_400),
                           endedAt: Date(timeIntervalSinceNow: -80_000), templateID: f.template.id)
        f.context.insert(past)
        let pe = WorkoutExercise(order: 0, exercise: f.chest)
        for (i, v) in [(95.0, 7), (95, 7), (95, 6)].enumerated() {
            pe.sets.append(SetEntry(order: i, weight: v.0, reps: v.1, completedAt: Date(), restSeconds: 100))
        }
        past.entries.append(pe)
        let again = Workout(name: past.name, templateID: past.templateID)
        f.context.insert(again)
        TemplateMerge.populate(again, repeating: past, template: f.template)
        #expect(again.sortedEntries[0].sortedSets.map(\.weight) == [95, 95, 95]) // values still copied
        for s in again.sortedEntries[0].sets { s.completedAt = Date() }
        #expect(!TemplateMerge.mergeIntoTemplate(again, into: f.template, apply: false))
        finishAndMerge(again, f)
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"]])
    }

    /// P1-b: delete set 1 mid-workout, tick the other three without typing: each keeps its own template values.
    @Test func deletedFirstSetThenTickRestKeepsTemplate() throws {
        let f = try fixture()
        let entry = f.workout.sortedEntries[0]
        let first = entry.sortedSets[0]
        entry.sets.removeAll { $0.id == first.id }
        f.context.delete(first)
        for (i, s) in entry.sortedSets.enumerated() { s.order = i }
        try f.context.save()
        for s in entry.sortedSets { tick(s, f.context) }
        #expect(entry.sortedSets.map { "\(Fmt.plain($0.weight ?? 0))x\($0.reps ?? 0)" } == ["90x7", "90x7", "90x6"])
        finishAndMerge(f.workout, f)
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"]])
    }

    /// P1-c: an added set must not be appended again by every Perform Again of the finished workout.
    @Test func performAgainDoesNotGrowTheTemplate() throws {
        let f = try fixture()
        let entry = f.workout.sortedEntries[0]
        for s in entry.sortedSets { complete(s, 90, 8) }
        entry.sets.append(SetEntry(order: 4, weight: 100, reps: 5, completedAt: Date(), restSeconds: 100))
        let curl = Exercise(name: "Bicep Curl (Cable)", category: .cable, bodyPart: .arms)
        f.context.insert(curl)
        let curlEntry = WorkoutExercise(order: 1, exercise: curl)
        curlEntry.sets.append(SetEntry(order: 0, weight: 30, reps: 10, completedAt: Date(), restSeconds: 60))
        f.workout.entries.append(curlEntry)
        finishAndMerge(f.workout, f)
        let once = values(f.template)
        #expect(once == [["90x8", "90x8", "90x8", "90x8", "100x5"], ["30x10"]])
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template, apply: false)) // merging twice: no-op
        for _ in 0..<3 {
            let again = Workout(name: f.workout.name, templateID: f.template.id)
            f.context.insert(again)
            TemplateMerge.populate(again, repeating: f.workout, template: f.template)
            for s in again.entries.flatMap(\.sets) { s.completedAt = Date() }
            #expect(!TemplateMerge.mergeIntoTemplate(again, into: f.template, apply: false))
            finishAndMerge(again, f)
            #expect(values(f.template) == once)
        }
    }

    /// P2-d: the template editor deletes 80x10 while the workout is active; set 2 must still write into 90x7.
    @Test func templateSetDeletedMidWorkoutDoesNotShiftValues() throws {
        let f = try fixture([(80, 10), (90, 7), (85, 6)])
        let te = f.template.sortedExercises[0]
        let opener = te.sortedSets[0]
        te.sets.removeAll { $0 === opener }
        f.context.delete(opener)
        for (i, s) in te.sortedSets.enumerated() { s.order = i }
        complete(f.workout.sortedEntries[0].sortedSets[1], 95, 7)
        finishAndMerge(f.workout, f)
        #expect(values(f.template) == [["95x7", "85x6"]])
    }

    /// P2-e: reordering the template's exercises mid-workout must not append both again.
    @Test func templateReorderedMidWorkoutDoesNotDuplicate() throws {
        let f = try fixture([(80, 10)])
        let fly = Exercise(name: "Chest Fly (Machine)", category: .machine, bodyPart: .chest)
        f.context.insert(fly)
        let flyTE = TemplateExercise(order: 1, exercise: fly)
        flyTE.sets.append(TemplateSet(order: 0, weight: 60, reps: 12, restSeconds: 60))
        f.template.exercises.append(flyTE)
        let workout = Workout(name: f.template.name, templateID: f.template.id)
        f.context.insert(workout)
        f.context.delete(f.workout)
        TemplateMerge.populate(workout, from: f.template)
        for te in f.template.exercises { te.order = te.order == 0 ? 1 : 0 } // fly first now
        complete(workout.sortedEntries[0].sortedSets[0], 85, 10)
        complete(workout.sortedEntries[1].sortedSets[0], 65, 12)
        finishAndMerge(workout, f)
        #expect(values(f.template) == [["65x12"], ["85x10"]])
    }

    /// P2-f: same exercise twice: the second entry's placeholder is its own template values, not the first entry's.
    @Test func duplicateExerciseEntriesKeepTheirOwnValues() throws {
        let context = try makeContext()
        let bench = Exercise(name: "Bench Press (Barbell)", category: .barbell, bodyPart: .chest)
        context.insert(bench)
        let template = WorkoutTemplate(name: "Bench")
        context.insert(template)
        for (i, v) in [(135.0, 5), (95, 10)].enumerated() {
            let te = TemplateExercise(order: i, exercise: bench)
            te.sets.append(TemplateSet(order: 0, weight: v.0, reps: v.1, restSeconds: 90))
            template.exercises.append(te)
        }
        let workout = Workout(name: "Bench", templateID: template.id)
        context.insert(workout)
        TemplateMerge.populate(workout, from: template)
        try context.save()
        for s in workout.entries.flatMap(\.sets) { tick(s, context) }
        TemplateMerge.mergeIntoTemplate(workout, into: template)
        #expect(values(template) == [["135x5"], ["95x10"]])
    }

    /// P2-d through the editor: deleting 80x10 in the editor keeps the other rows' ids, so set 2 lands on 90x7.
    @Test func editorDeleteMidWorkoutKeepsOrigins() throws {
        let f = try fixture([(80, 10), (90, 7), (85, 6)])
        var drafts = TemplateEditing.drafts(of: f.template)
        let ids = f.template.sortedExercises[0].sortedSets.map(\.uid)
        drafts[0].sets.remove(at: 0)
        TemplateEditing.apply(drafts, to: f.template, in: f.context)
        try f.context.save()
        #expect(f.template.sortedExercises[0].sortedSets.map(\.uid) == Array(ids.dropFirst()))
        complete(f.workout.sortedEntries[0].sortedSets[1], 95, 7)
        finishAndMerge(f.workout, f)
        #expect(values(f.template) == [["95x7", "85x6"]])
    }

    /// P2-e through the editor: moving an exercise keeps both rows (same ids, new order), no duplicates on merge.
    @Test func editorReorderMidWorkoutKeepsOrigins() throws {
        let f = try fixture([(80, 10)])
        let fly = Exercise(name: "Chest Fly (Machine)", category: .machine, bodyPart: .chest)
        f.context.insert(fly)
        let flyTE = TemplateExercise(order: 1, exercise: fly)
        flyTE.sets.append(TemplateSet(order: 0, weight: 60, reps: 12, restSeconds: 60))
        f.template.exercises.append(flyTE)
        f.context.delete(f.workout)
        let workout = Workout(name: f.template.name, templateID: f.template.id)
        f.context.insert(workout)
        TemplateMerge.populate(workout, from: f.template)
        var drafts = TemplateEditing.drafts(of: f.template)
        drafts.swapAt(0, 1)
        TemplateEditing.apply(drafts, to: f.template, in: f.context)
        complete(workout.sortedEntries[0].sortedSets[0], 85, 10)
        complete(workout.sortedEntries[1].sortedSets[0], 65, 12)
        finishAndMerge(workout, f)
        #expect(values(f.template) == [["65x12"], ["85x10"]])
    }

    /// P3-h: saving the editor keeps `seconds` on timed template sets, and new sets get it too.
    @Test func editorKeepsSeconds() throws {
        let context = try makeContext()
        let plank = Exercise(name: "Plank", category: .duration, bodyPart: .core)
        context.insert(plank)
        let template = WorkoutTemplate(name: "Plank")
        context.insert(template)
        let te = TemplateExercise(order: 0, exercise: plank)
        te.sets.append(TemplateSet(order: 0, seconds: 60, restSeconds: 60))
        template.exercises.append(te)
        var drafts = TemplateEditing.drafts(of: template)
        drafts[0].sets[0].rest = 90
        drafts[0].sets.append(.init(seconds: 45, rest: 60))
        TemplateEditing.apply(drafts, to: template, in: context)
        let sets = template.sortedExercises[0].sortedSets
        #expect(sets.map(\.seconds) == [60, 45])
        #expect(sets.map(\.restSeconds) == [90, 60])
    }

    /// Old stores: template rows without ids get them on first use, before any origin is handed out.
    @Test func missingIDsAreBackfilledOnStart() throws {
        let f = try fixture()
        for te in f.template.exercises { te.uid = nil; for ts in te.sets { ts.uid = nil } }
        let w = Workout(name: f.template.name, templateID: f.template.id)
        f.context.insert(w)
        TemplateMerge.populate(w, from: f.template)
        #expect(w.entries.flatMap(\.sets).allSatisfy { $0.templateSetID != nil })
        #expect(Set(f.template.exercises.flatMap(\.sets).compactMap(\.uid)).count == 4)
    }

    /// Origins deleted from the template mid-workout are skipped: never written onto another row, never re-added.
    @Test func deletedOriginsAreSkipped() throws {
        let f = try fixture([(80, 10), (90, 7), (85, 6)])
        let fly = Exercise(name: "Chest Fly (Machine)", category: .machine, bodyPart: .chest)
        f.context.insert(fly)
        let flyTE = TemplateExercise(order: 1, exercise: fly)
        flyTE.sets.append(TemplateSet(order: 0, weight: 60, reps: 12, restSeconds: 60))
        f.template.exercises.append(flyTE)
        f.context.delete(f.workout)
        let workout = Workout(name: f.template.name, templateID: f.template.id)
        f.context.insert(workout)
        TemplateMerge.populate(workout, from: f.template)
        var drafts = TemplateEditing.drafts(of: f.template)
        drafts[0].sets.remove(at: 0) // 80x10 gone
        drafts.remove(at: 1)         // fly gone
        TemplateEditing.apply(drafts, to: f.template, in: f.context)
        complete(workout.sortedEntries[0].sortedSets[0], 85, 10) // came from the deleted 80x10
        complete(workout.sortedEntries[1].sortedSets[0], 65, 12) // came from the deleted fly
        #expect(!TemplateMerge.mergeIntoTemplate(workout, into: f.template, apply: false))
        finishAndMerge(workout, f)
        #expect(values(f.template) == [["90x7", "85x6"]])
    }
}
