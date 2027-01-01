import Foundation
import SwiftData

/// Ready-made templates offered on an empty Start screen, built from library exercises. Not a program: plain lists of
/// exercises with three empty sets each, edited like any template.
public enum StarterTemplates {
    public struct Starter: Identifiable, Sendable {
        public let name: String
        /// Library names (`ExerciseLibrary`), in order.
        public let exercises: [String]
        public var id: String { name }
    }

    public static let all: [Starter] = [
        Starter(name: "Upper body", exercises: [
            "Bench Press (Dumbbell)", "Lat Pulldown (Cable)", "Shoulder Press (Machine)", "Seated Row (Cable)",
            "Bicep Curl (Dumbbell)", "Triceps Pushdown (Cable - Straight Bar)",
        ]),
        Starter(name: "Lower body", exercises: [
            "Leg Press", "Romanian Deadlift (Dumbbell)", "Leg Extension (Machine)", "Seated Leg Curl (Machine)",
            "Standing Calf Raise (Machine)",
        ]),
        Starter(name: "Full body", exercises: [
            "Goblet Squat (Kettlebell)", "Bench Press (Dumbbell)", "Lat Pulldown (Cable)", "Romanian Deadlift (Dumbbell)",
            "Shoulder Press (Machine)",
        ]),
    ]

    /// Adds `starter` with three empty sets per exercise (rest `rest` seconds), using the store's library exercises
    /// (seeded first when one is missing). A template of that name already there is returned instead: a second tap adds
    /// nothing.
    @discardableResult
    public static func add(_ starter: Starter, rest: Int, into context: ModelContext) throws -> WorkoutTemplate {
        let name = starter.name
        if let existing = try context.fetch(FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.name == name })).first {
            return existing
        }
        var exercises = try libraryExercises(in: context)
        if starter.exercises.contains(where: { exercises[$0] == nil }) {
            try ExerciseLibrary.seed(into: context)
            exercises = try libraryExercises(in: context)
        }
        let order = (try context.fetch(FetchDescriptor<WorkoutTemplate>()).map(\.sortOrder).max() ?? -1) + 1
        let template = WorkoutTemplate(name: name, sortOrder: order)
        context.insert(template)
        for (i, exerciseName) in starter.exercises.enumerated() {
            let te = TemplateExercise(order: i, exercise: exercises[exerciseName])
            template.exercises.append(te)
            for s in 0..<3 { te.sets.append(TemplateSet(order: s, restSeconds: rest)) }
        }
        try context.save()
        return template
    }

    /// Built-in exercises by library name (a renamed one is still found by its key).
    private static func libraryExercises(in context: ModelContext) throws -> [String: Exercise] {
        var byName: [String: Exercise] = [:]
        for e in try context.fetch(FetchDescriptor<Exercise>()) {
            if let key = e.libraryKey { byName[key] = e } else if !e.isCustom, byName[e.name] == nil { byName[e.name] = e }
        }
        return byName
    }
}
