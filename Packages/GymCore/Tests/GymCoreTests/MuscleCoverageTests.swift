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

/// Muscles by exercise name for the tests (the app reads them from exercises.json).
private let table: [String: ExerciseMuscles] = [
    "Chest Press": ExerciseMuscles(primary: [.chest], secondary: [.triceps, .deltoids]),
    "Leg Curl": ExerciseMuscles(primary: [.hamstring], secondary: []),
    "Curl": ExerciseMuscles(primary: [.biceps], secondary: [.forearm]),
    "Triceps Ext": ExerciseMuscles(primary: [.triceps], secondary: []),
]
private func muscles(_ e: Exercise) -> ExerciseMuscles? { table[e.name] }

@discardableResult
private func workout(_ ctx: ModelContext, _ names: [String], _ start: String, sets: Int = 3, done: Int? = nil,
                     warmups: Int = 0, finished: Bool = true) -> Workout {
    let w = Workout(name: names[0], startedAt: date(start), endedAt: finished ? date(start).addingTimeInterval(600) : nil)
    ctx.insert(w)
    for (order, name) in names.enumerated() {
        let ex = Exercise(name: name, category: .machine, bodyPart: .other)
        ctx.insert(ex)
        let e = WorkoutExercise(order: order, exercise: ex)
        w.entries.append(e)
        for i in 0..<warmups { e.sets.append(SetEntry(order: i, type: .warmup, weight: 20, reps: 10, completedAt: w.startedAt)) }
        for i in 0..<sets {
            e.sets.append(SetEntry(order: warmups + i, weight: 100, reps: 10, completedAt: i < (done ?? sets) ? w.startedAt : nil))
        }
    }
    return w
}

@Suite struct MuscleCoverageWeekTests {
    let now = date("2026-12-10 12:00:00") // Thursday; week starts Mon Dec 7

    @Test func primaryCountsFullySecondaryHalf() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-08 10:00:00", sets: 4)
        workout(ctx, ["Chest Press"], "2026-12-09 10:00:00", sets: 2)
        let s = MuscleCoverage.weekScores(try ctx.fetch(FetchDescriptor<Workout>()), muscles: muscles, now: now, calendar: cal)
        #expect(s[.chest] == 6)
        #expect(s[.triceps] == 3)
        #expect(s[.deltoids] == 3)
        #expect(s[.biceps] == nil)
    }

    @Test func onlyThisWeekFinishedWorkingSets() throws {
        let ctx = try makeContext()
        workout(ctx, ["Leg Curl"], "2026-12-06 23:59:00", sets: 5)                 // Sunday before: last week
        workout(ctx, ["Leg Curl"], "2026-12-07 00:00:00", sets: 1, warmups: 3)     // Monday 00:00: in, warm-ups out
        workout(ctx, ["Leg Curl"], "2026-12-10 11:00:00", sets: 4, done: 2)        // 2 of 4 ticked
        workout(ctx, ["Leg Curl"], "2026-12-10 11:30:00", sets: 3, finished: false) // active: not counted
        workout(ctx, ["Leg Curl"], "2026-12-14 09:00:00", sets: 3)                 // next week
        let s = MuscleCoverage.weekScores(try ctx.fetch(FetchDescriptor<Workout>()), muscles: muscles, now: now, calendar: cal)
        #expect(s[.hamstring] == 3)
    }

    @Test func unknownExerciseAndEmptyStore() throws {
        let ctx = try makeContext()
        workout(ctx, ["Mystery"], "2026-12-08 10:00:00")
        #expect(MuscleCoverage.weekScores(try ctx.fetch(FetchDescriptor<Workout>()), muscles: muscles, now: now, calendar: cal).isEmpty)
        #expect(MuscleCoverage.weekScores([], muscles: muscles, now: now, calendar: cal).isEmpty)
    }

    @Test func tiersAtTheirEdges() {
        #expect(MuscleCoverage.tier(0) == 0)
        #expect(MuscleCoverage.tier(0.5) == 1)
        #expect(MuscleCoverage.tier(4.5) == 1)
        #expect(MuscleCoverage.tier(5) == 2)
        #expect(MuscleCoverage.tier(9.5) == 2)
        #expect(MuscleCoverage.tier(10) == 3)
        #expect(MuscleCoverage.tier(80) == 3)
    }

    @Test func notHitListsMainGroupsWithNothingInBodyOrder() {
        let missing = MuscleCoverage.notHit([.chest: 4, .triceps: 0.5, .hamstring: 2])
        #expect(!missing.contains(.chest) && !missing.contains(.triceps) && !missing.contains(.hamstring))
        #expect(missing.contains(.biceps) && missing.contains(.quadriceps))
        #expect(!missing.contains(.neck)) // not a group anyone trains on purpose
        #expect(missing == MuscleRegion.mainGroups.filter { ![.chest, .triceps, .hamstring].contains($0) })
        #expect(MuscleCoverage.notHit([:]) == MuscleRegion.mainGroups)
    }
}

@Suite struct MuscleCoverageWorkoutTests {
    @Test func doneOnceAnySetIsTickedElseToDo() throws {
        let ctx = try makeContext()
        let w = workout(ctx, ["Chest Press", "Leg Curl", "Curl"], "2026-12-10 10:00:00", sets: 3, done: 0, finished: false)
        var s = MuscleCoverage.workoutStatus(w, muscles: muscles)
        #expect(s.done.isEmpty)
        #expect(s.toDo == [.chest, .hamstring, .biceps]) // primary muscles only
        #expect(s.total == 3)

        w.sortedEntries[1].sortedSets[0].completedAt = Date()
        s = MuscleCoverage.workoutStatus(w, muscles: muscles)
        #expect(s.done == [.hamstring])
        #expect(s.toDo == [.chest, .biceps])
    }

    @Test func aMuscleDoneByOneExerciseIsNotAlsoToDo() throws {
        let ctx = try makeContext()
        let w = workout(ctx, ["Triceps Ext", "Chest Press"], "2026-12-10 10:00:00", sets: 2, done: 0, finished: false)
        w.sortedEntries[0].sortedSets[1].completedAt = Date()
        let s = MuscleCoverage.workoutStatus(w, muscles: muscles)
        #expect(s.done == [.triceps])
        #expect(s.toDo == [.chest])
        #expect(s.total == 2)
    }

    @Test func warmUpTickCountsAsStartedAndUnknownExercisesAreSkipped() throws {
        let ctx = try makeContext()
        let w = workout(ctx, ["Curl", "Mystery"], "2026-12-10 10:00:00", sets: 1, done: 0, warmups: 1, finished: false)
        let s = MuscleCoverage.workoutStatus(w, muscles: muscles) // the warm-up set is completed
        #expect(s.done == [.biceps])
        #expect(s.toDo.isEmpty)
        #expect(MuscleCoverage.workoutStatus(Workout(name: "Empty"), muscles: muscles).total == 0)
    }

    @Test func removingAnExerciseDropsItsMuscles() throws {
        let ctx = try makeContext()
        let w = workout(ctx, ["Chest Press", "Leg Curl"], "2026-12-10 10:00:00", sets: 1, done: 0, finished: false)
        let leg = w.sortedEntries[1]
        w.entries.removeAll { $0 === leg }
        ctx.delete(leg)
        #expect(MuscleCoverage.workoutStatus(w, muscles: muscles).toDo == [.chest])
    }
}

@Suite struct ExerciseMusclesLookupTests {
    @Test func builtInUsesTheLibraryCustomFallsBackToBodyPart() throws {
        let media = try ExerciseMedia(url: ExerciseMediaTests.folder.appending(path: "exercises.json"))
        let press = Exercise(name: "Chest Press (Machine)", category: .machine, bodyPart: .chest)
        let m = MuscleCoverage.muscles(for: press, media: media)
        #expect(m.primary.contains(.chest))
        #expect(m.primary.isDisjoint(with: m.secondary))

        let custom = Exercise(name: "My Hip Thing", category: .machine, bodyPart: .legs, isCustom: true)
        #expect(MuscleCoverage.muscles(for: custom, media: media).primary == [.quadriceps, .hamstring, .gluteal])
        #expect(MuscleCoverage.muscles(for: custom, media: nil).secondary.isEmpty)
        let cardio = Exercise(name: "Bike", category: .cardio, bodyPart: .cardio, isCustom: true)
        #expect(MuscleCoverage.muscles(for: cardio, media: media).primary.isEmpty)
    }
}

@Suite struct BodyHeightTests {
    @Test func feetAndInchesRoundTrip() {
        #expect(BodyHeight.inches(feet: 5, inches: 10) == 70)
        #expect(BodyHeight.parts(70) == (5, 10))
        #expect(BodyHeight.parts(71.6) == (6, 0)) // rounds to the nearest inch
        #expect(BodyHeight.parts(59.4) == (4, 11))
        #expect(BodyHeight.text(70) == "5′ 10″")
        #expect(BodyHeight.text(72) == "6′ 0″")
    }
}
