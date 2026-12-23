import Foundation
import SwiftData

/// Deleting data together with the user's exercise photo files, so no orphaned JPEGs stay in the App Group folder.
public enum DataReset {
    /// Deletes every workout, template, exercise and measurement and every file in `photosDirectory`, then restores
    /// the built-in exercise list. Files are removed only after the store saved.
    public static func deleteAll(context: ModelContext, photosDirectory: URL) throws {
        // One by one, not `delete(model:)`: on a store file that batch delete fails as soon as there are workouts
        // ("mandatory OTO nullify inverse on SetEntry/workoutExercise"), and nothing was deleted at all.
        do {
            try deleteAllButExercises(context: context)
            for exercise in try context.fetch(FetchDescriptor<Exercise>()) { context.delete(exercise) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        ExercisePhotoFiles.removeAll(in: photosDirectory)
        _ = try ExerciseLibrary.seed(into: context)
    }

    /// Without saving. Also entries and sets that lost their parent, which no cascade reaches.
    static func deleteAllButExercises(context: ModelContext) throws {
        func deleteEach<T: PersistentModel>(_: T.Type) throws {
            for model in try context.fetch(FetchDescriptor<T>()) where !model.isDeleted { context.delete(model) }
        }
        try deleteEach(Workout.self)
        try deleteEach(WorkoutTemplate.self)
        try deleteEach(WorkoutExercise.self)
        try deleteEach(TemplateExercise.self)
        try deleteEach(SetEntry.self)
        try deleteEach(TemplateSet.self)
        try deleteEach(BodyMeasurement.self)
    }

    /// Deletes one exercise and its photo file (after the store saved).
    public static func delete(_ exercise: Exercise, context: ModelContext, photosDirectory: URL) throws {
        let photo = exercise.photoFileName
        context.delete(exercise)
        try context.save()
        if let photo { ExercisePhotoFiles.remove(photo, in: photosDirectory) }
    }
}
