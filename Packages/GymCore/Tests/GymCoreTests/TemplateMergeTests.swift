import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Template update on finish merges by each set's origin (verifier round 2, P1).
@Suite struct TemplateMergeTests {
    struct Fixture {
        let context: ModelContext
        let template: WorkoutTemplate
        let chest: Exercise
        let workout: Workout
    }

    /// Template "Chest Press Machine": 80x10, 90x7, 90x7, 90x6 (rests 90, 100, 100, 100); a workout started from it.
    func fixture(_ values: [(Double, Int)] = [(80, 10), (90, 7), (90, 7), (90, 6)]) throws -> Fixture {
        let context = try makeContext()
        let chest = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        context.insert(chest)
        let template = WorkoutTemplate(name: "Chest Press Machine")
        context.insert(template)
        let te = TemplateExercise(order: 0, exercise: chest)
        template.exercises.append(te)
        for (i, v) in values.enumerated() {
            te.sets.append(TemplateSet(order: i, weight: v.0, reps: v.1, restSeconds: i == 0 ? 90 : 100))
        }
        let workout = Workout(name: template.name, templateID: template.id)
        context.insert(workout)
        TemplateMerge.populate(workout, from: template)
        return Fixture(context: context, template: template, chest: chest, workout: workout)
    }

    func values(_ t: WorkoutTemplate) -> [[String]] {
        t.sortedExercises.map { $0.sortedSets.map { "\(Fmt.plain($0.weight ?? 0))x\($0.reps ?? 0)" } }
    }

    func complete(_ set: SetEntry, _ w: Double, _ r: Int) {
        set.weight = w; set.reps = r; set.completedAt = Date()
    }

    @Test func populateTagsOrigins() throws {
        let f = try fixture()
        let sets = f.workout.sortedEntries[0].sortedSets
        let te = f.template.sortedExercises[0]
        #expect(f.workout.sortedEntries[0].templateExerciseID == te.uid)
        #expect(sets.map(\.templateSetID) == te.sortedSets.map(\.uid))
        #expect(Set(te.sets.compactMap(\.uid)).count == 4)
        #expect(sets.allSatisfy { $0.weight == nil && $0.reps == nil })
    }

    /// The verifier's repro: skip set 1, complete 2-4 at 95, discard unfinished. Opener must stay 80x10.
    @Test func skippedFirstSetKeepsOpener() throws {
        let f = try fixture()
        let sets = f.workout.sortedEntries[0].sortedSets
        complete(sets[1], 95, 7); complete(sets[2], 95, 7); complete(sets[3], 95, 6)
        TemplateMerge.discardUnfinished(f.workout, in: f.context)
        #expect(f.workout.sortedEntries[0].sets.count == 3)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template, apply: false))
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"]]) // dry run changes nothing
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["80x10", "95x7", "95x7", "95x6"]])
    }

    @Test func deletedMiddleSetLeavesItsTemplateSet() throws {
        let f = try fixture()
        let entry = f.workout.sortedEntries[0]
        let sets = entry.sortedSets
        entry.sets.removeAll { $0.id == sets[1].id }
        f.context.delete(sets[1])
        for (i, s) in entry.sortedSets.enumerated() { s.order = i }
        complete(sets[0], 85, 10); complete(sets[2], 95, 7); complete(sets[3], 95, 6)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["85x10", "90x7", "95x7", "95x6"]])
    }

    @Test func addedSetIsAppended() throws {
        let f = try fixture()
        let entry = f.workout.sortedEntries[0]
        for s in entry.sortedSets { complete(s, 90, 8) }
        let extra = SetEntry(order: 4, weight: 100, reps: 5, completedAt: Date(), restSeconds: 120)
        entry.sets.append(extra)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["90x8", "90x8", "90x8", "90x8", "100x5"]])
        #expect(f.template.sortedExercises[0].sortedSets.last?.restSeconds == 120)
    }

    @Test func addedExerciseIsAppendedAndUncheckedOnesAreNot() throws {
        let f = try fixture()
        let fly = Exercise(name: "Chest Fly (Machine)", category: .machine, bodyPart: .chest)
        let curl = Exercise(name: "Bicep Curl (Cable)", category: .cable, bodyPart: .arms)
        f.context.insert(fly); f.context.insert(curl)
        let flyEntry = WorkoutExercise(order: 1, exercise: fly)
        flyEntry.sets.append(SetEntry(order: 0, weight: 60, reps: 12, completedAt: Date(), restSeconds: 60))
        flyEntry.sets.append(SetEntry(order: 1, weight: 60, reps: 10, restSeconds: 60)) // not checked
        let curlEntry = WorkoutExercise(order: 2, exercise: curl)
        curlEntry.sets.append(SetEntry(order: 0, weight: 30, reps: 10, restSeconds: 60)) // nothing checked
        f.workout.entries.append(flyEntry); f.workout.entries.append(curlEntry)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"], ["60x12"]])
        #expect(f.template.sortedExercises[1].exercise?.name == "Chest Fly (Machine)")
    }

    @Test func nothingCompletedChangesNothing() throws {
        let f = try fixture()
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template, apply: false))
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        TemplateMerge.discardUnfinished(f.workout, in: f.context)
        #expect(f.workout.entries.isEmpty)
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"]])
    }

    @Test func sameValuesReportNoChange() throws {
        let f = try fixture()
        let sets = f.workout.sortedEntries[0].sortedSets
        complete(sets[0], 80, 10); complete(sets[1], 90, 7)
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
    }

    @Test func setTypeAndRestAreCopied() throws {
        let f = try fixture()
        let s = f.workout.sortedEntries[0].sortedSets[0]
        complete(s, 80, 10)
        s.type = .warmup
        s.restSeconds = 45
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        let t = f.template.sortedExercises[0].sortedSets[0]
        #expect(t.type == .warmup && t.restSeconds == 45)
    }

    @Test func timedSetsCopySeconds() throws {
        let context = try makeContext()
        let plank = Exercise(name: "Plank", category: .duration, bodyPart: .core)
        context.insert(plank)
        let template = WorkoutTemplate(name: "Plank")
        context.insert(template)
        let te = TemplateExercise(order: 0, exercise: plank)
        te.sets.append(TemplateSet(order: 0, seconds: 60, restSeconds: 60))
        te.sets.append(TemplateSet(order: 1, seconds: 60, restSeconds: 60))
        template.exercises.append(te)
        let workout = Workout(name: "Plank", templateID: template.id)
        context.insert(workout)
        TemplateMerge.populate(workout, from: template)
        let s = workout.sortedEntries[0].sortedSets[1]
        s.seconds = 90; s.completedAt = Date()
        TemplateMerge.discardUnfinished(workout, in: context)
        #expect(TemplateMerge.mergeIntoTemplate(workout, into: template))
        #expect(template.sortedExercises[0].sortedSets.map(\.seconds) == [60, 90])
    }

    @Test func replacedExerciseDoesNotOverwriteTheOriginal() throws {
        let f = try fixture()
        let other = Exercise(name: "Bench Press (Barbell)", category: .barbell, bodyPart: .chest)
        f.context.insert(other)
        let entry = f.workout.sortedEntries[0]
        entry.exercise = other
        complete(entry.sortedSets[0], 135, 5)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"], ["135x5"]])
    }

    @Test func legacyWorkoutWithoutOriginsIsLeftAlone() throws {
        let f = try fixture()
        for e in f.workout.entries { e.templateExerciseID = nil; for s in e.sets { s.templateSetID = nil } }
        for s in f.workout.sortedEntries[0].sortedSets { complete(s, 100, 5) }
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == [["80x10", "90x7", "90x7", "90x6"]])
    }

    @Test func originMatchedAndAddedSetsMergeTogether() throws {
        let f = try fixture()
        let entry = f.workout.sortedEntries[0]
        complete(entry.sortedSets[1], 95, 7)
        entry.sets.append(SetEntry(order: 4, weight: 100, reps: 5, completedAt: Date(), restSeconds: 100))
        TemplateMerge.discardUnfinished(f.workout, in: f.context)
        #expect(TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        let once = values(f.template)
        #expect(once == [["80x10", "95x7", "90x7", "90x6", "100x5"]])
        // The appended set's new template id was written back: merging again (dry or real) changes nothing.
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template, apply: false))
        #expect(!TemplateMerge.mergeIntoTemplate(f.workout, into: f.template))
        #expect(values(f.template) == once)
    }

    /// Round 3 (P1-a): legacy workouts are no longer mapped by position; values are copied, origins stay empty.
    @Test func performAgainCopiesLegacyValuesWithoutOrigins() throws {
        let f = try fixture()
        // A past workout recorded before origins existed: 3 sets, no tags.
        let past = Workout(name: f.template.name, templateID: f.template.id)
        f.context.insert(past)
        let pe = WorkoutExercise(order: 0, exercise: f.chest)
        for i in 0..<3 { pe.sets.append(SetEntry(order: i, weight: 90, reps: 8, completedAt: Date(), restSeconds: 100)) }
        past.entries.append(pe)
        let again = Workout(name: past.name, templateID: past.templateID)
        f.context.insert(again)
        TemplateMerge.populate(again, repeating: past, template: f.template)
        #expect(again.sortedEntries[0].templateExerciseID == nil)
        #expect(again.sortedEntries[0].sortedSets.allSatisfy { $0.templateSetID == nil })
        #expect(again.sortedEntries[0].sortedSets.map(\.weight) == [90, 90, 90])
    }
}
