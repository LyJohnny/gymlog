import Foundation
import SwiftData

/// Building a workout from a template, discarding unfinished sets, and merging a finished workout back into its
/// template by each set's ORIGIN (not its position, which shifts when sets are skipped or deleted).
public enum TemplateMerge {
    /// Exercises and sets of a new workout started from `template`: types, seconds and rests copied, weight/reps left
    /// empty (the template values show as placeholders), every set tagged with the template set it came from.
    public static func populate(_ workout: Workout, from template: WorkoutTemplate) {
        for (ei, te) in template.sortedExercises.enumerated() {
            let entry = WorkoutExercise(order: te.order, exercise: te.exercise, notes: te.notes)
            entry.templateExerciseIndex = ei
            workout.entries.append(entry)
            for (si, ts) in te.sortedSets.enumerated() {
                let set = SetEntry(order: ts.order, type: ts.type, seconds: ts.seconds, restSeconds: ts.restSeconds)
                set.templateSetIndex = si
                entry.sets.append(set)
            }
        }
    }

    /// "Perform again": copies a past workout (values included). Origins come from the past workout when it has them;
    /// for workouts recorded before origins existed they are matched to `template` by exercise and set position.
    public static func populate(_ workout: Workout, repeating past: Workout, template: WorkoutTemplate?) {
        let tExercises = template?.sortedExercises ?? []
        var used = Set<Int>()
        let pastHasOrigins = past.entries.contains { $0.templateExerciseIndex != nil }
        for (i, old) in past.sortedEntries.enumerated() {
            let entry = WorkoutExercise(order: i, exercise: old.exercise, notes: old.notes)
            if pastHasOrigins {
                entry.templateExerciseIndex = old.templateExerciseIndex
            } else if template != nil, let ti = tExercises.indices.first(where: {
                !used.contains($0) && tExercises[$0].exercise?.persistentModelID == old.exercise?.persistentModelID
            }) {
                used.insert(ti)
                entry.templateExerciseIndex = ti
            }
            workout.entries.append(entry)
            let tSetCount = entry.templateExerciseIndex.flatMap { $0 < tExercises.count ? tExercises[$0].sets.count : nil } ?? 0
            for (j, s) in old.sortedSets.enumerated() {
                let set = SetEntry(order: j, type: s.type, weight: s.weight, reps: s.reps, distance: s.distance,
                                   seconds: s.seconds, restSeconds: s.restSeconds)
                set.templateSetIndex = pastHasOrigins ? s.templateSetIndex : (j < tSetCount ? j : nil)
                entry.sets.append(set)
            }
        }
    }

    /// Finish with "Discard unfinished": removes unchecked sets and then exercises left empty, renumbering what stays.
    /// Origins are kept, so a later merge still knows which template set each remaining set belongs to.
    public static func discardUnfinished(_ workout: Workout, in context: ModelContext) {
        for entry in workout.entries {
            for set in entry.sets where !set.isCompleted {
                entry.sets.removeAll { $0.id == set.id }
                context.delete(set)
            }
            for (i, s) in entry.sortedSets.enumerated() { s.order = i }
        }
        for entry in workout.entries where entry.sets.isEmpty {
            workout.entries.removeAll { $0 === entry }
            context.delete(entry)
        }
    }

    /// Merges a workout's COMPLETED sets into its template. Returns whether anything changed (or, with `apply: false`,
    /// whether something would change, leaving the template untouched).
    /// - A completed set whose origin still exists copies weight, reps, seconds, rest and type onto that template set.
    /// - Completed sets without an origin are appended after the exercise's last template set, in workout order.
    /// - Completed sets of an exercise that is not in the template (added, or replaced by another exercise) append it.
    /// - Nothing is ever removed or reordered; unchecked, discarded and deleted sets leave the template as it was.
    /// - A workout with no origins at all (started before origins existed) is left alone rather than guessed at.
    @discardableResult
    public static func mergeIntoTemplate(_ workout: Workout, into template: WorkoutTemplate, apply: Bool = true) -> Bool {
        let entries = workout.sortedEntries
        guard entries.contains(where: { $0.templateExerciseIndex != nil }) else { return false }
        let tExercises = template.sortedExercises
        var changed = false
        var nextExerciseOrder = (tExercises.map(\.order).max() ?? -1) + 1
        for entry in entries {
            let done = entry.sortedSets.filter(\.isCompleted)
            guard !done.isEmpty else { continue }
            if let ei = entry.templateExerciseIndex, ei < tExercises.count,
               tExercises[ei].exercise?.persistentModelID == entry.exercise?.persistentModelID {
                let te = tExercises[ei]
                let tSets = te.sortedSets
                var nextSetOrder = (tSets.map(\.order).max() ?? -1) + 1
                for s in done {
                    if let si = s.templateSetIndex, si < tSets.count {
                        let t = tSets[si]
                        let same = t.weight == s.weight && t.reps == s.reps && t.seconds == s.seconds
                            && t.restSeconds == s.restSeconds && t.type == s.type
                        guard !same else { continue }
                        changed = true
                        guard apply else { continue }
                        t.weight = s.weight; t.reps = s.reps; t.seconds = s.seconds
                        t.restSeconds = s.restSeconds; t.type = s.type
                    } else {
                        changed = true
                        guard apply else { continue }
                        te.sets.append(templateSet(from: s, order: nextSetOrder))
                        nextSetOrder += 1
                    }
                }
            } else {
                changed = true
                guard apply else { continue }
                let te = TemplateExercise(order: nextExerciseOrder, exercise: entry.exercise, notes: entry.notes)
                nextExerciseOrder += 1
                template.exercises.append(te)
                for (i, s) in done.enumerated() { te.sets.append(templateSet(from: s, order: i)) }
            }
        }
        return changed
    }

    private static func templateSet(from s: SetEntry, order: Int) -> TemplateSet {
        TemplateSet(order: order, type: s.type, weight: s.weight, reps: s.reps, seconds: s.seconds, restSeconds: s.restSeconds)
    }
}
