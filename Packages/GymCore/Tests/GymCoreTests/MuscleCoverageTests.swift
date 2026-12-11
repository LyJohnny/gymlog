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

/// Pass 5: the in-workout strip covers the whole day (his workouts are one exercise each, several a day).
@Suite struct MuscleCoverageDayTests {
    private func all(_ ctx: ModelContext) throws -> [Workout] { try ctx.fetch(FetchDescriptor<Workout>()) }

    @Test func earlierTodayDoneNowAndToDo() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-10 09:00:00", sets: 3)                         // finished earlier today
        let current = workout(ctx, ["Curl", "Leg Curl"], "2026-12-10 10:00:00", sets: 2, done: 0, finished: false)
        current.sortedEntries[0].sortedSets[0].completedAt = Date()                           // a curl set ticked
        let s = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(s.earlier == [.chest])
        #expect(s.doneNow == [.biceps])
        #expect(s.toDo == [.hamstring])
        #expect(s.done == [.chest, .biceps])
    }

    @Test func warmUpsDoNotCountEarlierOrNow() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-10 09:00:00", sets: 0, warmups: 2)              // only warm-ups ticked
        let current = workout(ctx, ["Curl"], "2026-12-10 10:00:00", sets: 2, done: 0, warmups: 1, finished: false)
        let s = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(s.earlier.isEmpty)
        #expect(s.doneNow.isEmpty)       // its warm-up is ticked, no working set yet
        #expect(s.toDo == [.biceps])
    }

    @Test func unfinishedOtherWorkoutsAreLeftOut() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-10 08:00:00", sets: 3, finished: false)        // paused, ticked sets
        workout(ctx, ["Leg Curl"], "2026-12-10 09:00:00", sets: 2, done: 0)                   // finished, nothing ticked
        let current = workout(ctx, ["Curl"], "2026-12-10 10:00:00", sets: 2, done: 0, finished: false)
        let s = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(s.earlier.isEmpty)
        #expect(s.toDo == [.biceps])
    }

    @Test func dayBoundaryIsTheUsersTimeZone() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-09 23:30:00", sets: 3)   // New York: yesterday (04:30 UTC today)
        workout(ctx, ["Leg Curl"], "2026-12-10 00:00:00", sets: 3)      // New York midnight: today
        let current = workout(ctx, ["Curl"], "2026-12-10 10:00:00", sets: 1, done: 0, finished: false)
        let ny = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(ny.earlier == [.hamstring])
        var utc = cal
        utc.timeZone = TimeZone(identifier: "UTC")!
        let u = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: utc)
        #expect(u.earlier == [.chest, .hamstring])
    }

    @Test func aMuscleAlreadyDoneEarlierIsNotToDo() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-10 09:00:00", sets: 3)
        let current = workout(ctx, ["Chest Press", "Triceps Ext"], "2026-12-10 10:00:00", sets: 2, done: 0, finished: false)
        var s = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(s.earlier == [.chest])
        #expect(s.toDo == [.triceps])                 // chest is not asked for again
        // Ticking chest now moves it to "done now" (shown once, not as both).
        current.sortedEntries[0].sortedSets[0].completedAt = Date()
        s = MuscleCoverage.dayStatus(current: current, others: try all(ctx), muscles: muscles, calendar: cal)
        #expect(s.doneNow == [.chest])
        #expect(s.earlier.isEmpty)
        #expect(s.toDo == [.triceps])
    }

    @Test func theCurrentWorkoutInOthersIsIgnoredAndEmptyWorks() throws {
        let ctx = try makeContext()
        let current = workout(ctx, ["Curl"], "2026-12-10 10:00:00", sets: 2, done: 0)
        current.endedAt = nil
        let s = MuscleCoverage.dayStatus(current: current, others: [current], muscles: muscles, calendar: cal)
        #expect(s.earlier.isEmpty && s.doneNow.isEmpty && s.toDo == [.biceps])
        let empty = MuscleCoverage.dayStatus(current: Workout(name: "Empty"), others: [], muscles: muscles, calendar: cal)
        #expect(empty.done.isEmpty && empty.toDo.isEmpty)
    }
}

/// History: what a day, a week or one workout worked.
@Suite struct MuscleCoverageHistoryTests {
    @Test func workedUnionsPrimaryAndSecondaryOfTickedWorkingSets() throws {
        let ctx = try makeContext()
        let a = workout(ctx, ["Chest Press"], "2026-12-10 09:00:00", sets: 3)
        let b = workout(ctx, ["Triceps Ext", "Curl"], "2026-12-10 10:00:00", sets: 2)
        b.sortedEntries[1].sets.forEach { $0.completedAt = nil }              // curl never ticked
        let c = workout(ctx, ["Leg Curl"], "2026-12-10 11:00:00", sets: 0, warmups: 2) // warm-ups only
        let m = MuscleCoverage.worked([a, b, c], muscles: muscles)
        #expect(m.primary == [.chest, .triceps])
        #expect(m.secondary == [.deltoids])                                    // triceps is primary, so not secondary
        #expect(MuscleCoverage.worked([], muscles: muscles) == ExerciseMuscles(primary: [], secondary: []))
    }

    @Test func weekSummariesCarryTheSameScoresAsProfile() throws {
        let ctx = try makeContext()
        workout(ctx, ["Chest Press"], "2026-12-08 10:00:00", sets: 4)
        workout(ctx, ["Leg Curl"], "2026-12-09 10:00:00", sets: 2, warmups: 1)
        workout(ctx, ["Curl"], "2026-12-02 10:00:00", sets: 3)                 // the week before
        workout(ctx, ["Curl"], "2026-12-09 12:00:00", sets: 3, finished: false) // active
        let all = try ctx.fetch(FetchDescriptor<Workout>())
        let now = date("2026-12-10 12:00:00")
        let weeks = HistoryWeeks.summaries(all, now: now, calendar: cal, muscles: muscles)
        #expect(weeks.count == 2)
        #expect(weeks[0].muscleScores == MuscleCoverage.weekScores(all, muscles: muscles, now: now, calendar: cal))
        #expect(weeks[0].muscleScores[.chest] == 4 && weeks[0].muscleScores[.hamstring] == 2)
        #expect(weeks[1].muscleScores == [.biceps: 3, .forearm: 1.5])
        // Without a muscle lookup the scores stay empty (old callers).
        #expect(HistoryWeeks.summaries(all, now: now, calendar: cal)[0].muscleScores.isEmpty)
    }
}
