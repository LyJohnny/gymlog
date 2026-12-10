import Foundation
import SwiftData

/// Deleting data together with the user's exercise photo files, so no orphaned JPEGs stay in the App Group folder.
public enum DataReset {
    /// Deletes every workout, template, exercise and measurement and every file in `photosDirectory`, then restores
    /// the built-in exercise list. Files are removed only after the store saved.
    public static func deleteAll(context: ModelContext, photosDirectory: URL) throws {
        try context.delete(model: SetEntry.self)
        try context.delete(model: WorkoutExercise.self)
        try context.delete(model: Workout.self)
        try context.delete(model: TemplateSet.self)
        try context.delete(model: TemplateExercise.self)
        try context.delete(model: WorkoutTemplate.self)
        try context.delete(model: Exercise.self)
        try context.delete(model: BodyMeasurement.self)
        try context.save()
        ExercisePhotoFiles.removeAll(in: photosDirectory)
        _ = try ExerciseLibrary.seed(into: context)
    }

    /// Deletes one exercise and its photo file (after the store saved).
    public static func delete(_ exercise: Exercise, context: ModelContext, photosDirectory: URL) throws {
        let photo = exercise.photoFileName
        context.delete(exercise)
        try context.save()
        if let photo { ExercisePhotoFiles.remove(photo, in: photosDirectory) }
    }
}
