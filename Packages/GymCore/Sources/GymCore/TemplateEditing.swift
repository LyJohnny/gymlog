import Foundation
import SwiftData

/// Editable copy of a template for the template editor. Saving updates the template IN PLACE: rows that survive the
/// edit keep their `uid` (and everything the editor does not show, like `seconds`), so a workout running from this
/// template still merges each set into the right template set after the edit.
public enum TemplateEditing {
    public struct SetDraft: Identifiable {
        public let id = UUID()
        /// `TemplateSet.uid` of the row this draft edits; nil = new set.
        public var uid: UUID?
        public var type: SetType
        public var weight: Double?
        public var reps: Int?
        public var seconds: Double?
        public var rest: Int

        public init(uid: UUID? = nil, type: SetType = .normal, weight: Double? = nil, reps: Int? = nil,
                    seconds: Double? = nil, rest: Int) {
            self.uid = uid; self.type = type; self.weight = weight; self.reps = reps; self.seconds = seconds; self.rest = rest
        }
    }

    public struct ExerciseDraft: Identifiable {
        public let id = UUID()
        /// `TemplateExercise.uid` of the row this draft edits; nil = new exercise.
        public var uid: UUID?
        public let exercise: Exercise
        public var notes: String
        public var sets: [SetDraft]

        public init(uid: UUID? = nil, exercise: Exercise, notes: String = "", sets: [SetDraft]) {
            self.uid = uid; self.exercise = exercise; self.notes = notes; self.sets = sets
        }
    }

    public static func drafts(of template: WorkoutTemplate) -> [ExerciseDraft] {
        TemplateMerge.ensureIDs(template)
        return template.sortedExercises.compactMap { te in
            guard let exercise = te.exercise else { return nil }
            return ExerciseDraft(uid: te.uid, exercise: exercise, notes: te.notes, sets: te.sortedSets.map {
                SetDraft(uid: $0.uid, type: $0.type, weight: $0.weight, reps: $0.reps, seconds: $0.seconds, rest: $0.restSeconds)
            })
        }
    }

    /// Writes `drafts` into `template`: matching rows (by uid) are updated and reordered, missing ones deleted,
    /// drafts without a matching row created.
    public static func apply(_ drafts: [ExerciseDraft], to template: WorkoutTemplate, in context: ModelContext) {
        var oldExercises: [UUID: TemplateExercise] = [:]
        for te in template.exercises { if let id = te.uid { oldExercises[id] = te } }
        var keptExercises = Set<ObjectIdentifier>()
        for (i, d) in drafts.enumerated() {
            let te: TemplateExercise
            if let id = d.uid, let old = oldExercises[id], old.exercise?.persistentModelID == d.exercise.persistentModelID {
                te = old
                te.order = i
            } else {
                te = TemplateExercise(order: i, exercise: d.exercise)
                template.exercises.append(te)
            }
            keptExercises.insert(ObjectIdentifier(te))
            te.notes = d.notes
            var oldSets: [UUID: TemplateSet] = [:]
            for ts in te.sets { if let id = ts.uid { oldSets[id] = ts } }
            var keptSets = Set<ObjectIdentifier>()
            for (j, sd) in d.sets.enumerated() {
                let ts: TemplateSet
                if let id = sd.uid, let old = oldSets[id] {
                    ts = old
                } else {
                    ts = TemplateSet(order: j)
                    te.sets.append(ts)
                }
                keptSets.insert(ObjectIdentifier(ts))
                ts.order = j; ts.type = sd.type; ts.weight = sd.weight; ts.reps = sd.reps
                ts.seconds = sd.seconds; ts.restSeconds = sd.rest
            }
            for ts in te.sets where !keptSets.contains(ObjectIdentifier(ts)) {
                te.sets.removeAll { $0 === ts }
                context.delete(ts)
            }
        }
        for te in template.exercises where !keptExercises.contains(ObjectIdentifier(te)) {
            template.exercises.removeAll { $0 === te }
            context.delete(te)
        }
    }
}
