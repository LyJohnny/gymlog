import Foundation
import SwiftData
import Testing
@testable import GymCore

/// Starter templates on an empty Start screen (launch review item 5).
@Suite struct StarterTemplatesTests {
    @Test func everyStarterUsesLibraryExercises() {
        #expect(StarterTemplates.all.map(\.name) == ["Upper body", "Lower body", "Full body"])
        for starter in StarterTemplates.all {
            #expect(!starter.exercises.isEmpty)
            for name in starter.exercises { #expect(ExerciseLibrary.item(named: name) != nil, "\(name) not in the library") }
        }
    }

    @Test func addBuildsTheTemplateFromTheStoredExercises() throws {
        let context = try makeContext()
        try ExerciseLibrary.seed(into: context)
        let starter = StarterTemplates.all[0]
        let template = try StarterTemplates.add(starter, rest: 90, into: context)
        let stored = try context.fetch(FetchDescriptor<WorkoutTemplate>())
        #expect(stored.count == 1)
        #expect(template.name == starter.name)
        #expect(template.sortedExercises.map { $0.exercise?.name } == starter.exercises)
        for te in template.sortedExercises {
            #expect(te.sets.count == 3)
            #expect(te.sets.allSatisfy { $0.restSeconds == 90 && $0.weight == nil && $0.reps == nil })
        }
        // No duplicate exercises were made: each one is the library's.
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == ExerciseLibrary.items.count)
    }

    /// A double tap (or a second tap after the first landed) adds nothing.
    @Test func addingTwiceKeepsOne() throws {
        let context = try makeContext()
        try ExerciseLibrary.seed(into: context)
        let starter = StarterTemplates.all[2]
        let first = try StarterTemplates.add(starter, rest: 120, into: context)
        let second = try StarterTemplates.add(starter, rest: 120, into: context)
        #expect(first.id == second.id)
        #expect(try context.fetchCount(FetchDescriptor<WorkoutTemplate>()) == 1)
    }

    /// A store whose library was never seeded (or lost an exercise) still gets every exercise.
    @Test func addSeedsMissingExercises() throws {
        let context = try makeContext()
        let template = try StarterTemplates.add(StarterTemplates.all[1], rest: 120, into: context)
        #expect(template.sortedExercises.allSatisfy { $0.exercise != nil })
    }
}
