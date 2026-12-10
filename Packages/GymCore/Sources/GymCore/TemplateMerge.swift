import Foundation
import SwiftData

/// Building a workout from a template, discarding unfinished sets, and merging a finished workout back into its
/// template by each set's ORIGIN: the stable `uid` of the template set / exercise it came from. Never by position,
/// which shifts when sets are deleted in the workout or the template is edited while the workout runs.
public enum TemplateMerge {
    /// Gives template rows created before ids existed (old stores) an id. Must run before origins are handed out.
    public static func ensureIDs(_ template: WorkoutTemplate) {
        for te in template.exercises {
            if te.uid == nil { te.uid = UUID() }
            for ts in te.sets where ts.uid == nil { ts.uid = UUID() }
        }
    }

    /// Exercises and sets of a new workout started from `template`: types, seconds and rests copied, weight/reps left
    /// empty (the template values show as placeholders), every entry and set tagged with the template row it came from.
    public static func populate(_ workout: Workout, from template: WorkoutTemplate) {
        ensureIDs(template)
        for te in template.sortedExercises {
            let entry = WorkoutExercise(order: te.order, exercise: te.exercise, notes: te.notes)
            entry.templateExerciseID = te.uid
            workout.entries.append(entry)
            for ts in te.sortedSets {
                let set = SetEntry(order: ts.order, type: ts.type, seconds: ts.seconds, restSeconds: ts.restSeconds)
                set.templateSetID = ts.uid
                entry.sets.append(set)
            }
        }
    }

    /// "Perform again": copies a past workout (values included) with the past workout's origins. A workout recorded
    /// before origins existed (imported, legacy) gets none, so finishing it leaves the template alone: no guessing.
    /// Origins whose template row was deleted since are kept on purpose: the merge then skips them instead of
    /// re-adding what was deleted from the template. `template` only backfills ids on an old store.
    public static func populate(_ workout: Workout, repeating past: Workout, template: WorkoutTemplate?) {
        if let template { ensureIDs(template) }
        for (i, old) in past.sortedEntries.enumerated() {
            let entry = WorkoutExercise(order: i, exercise: old.exercise, notes: old.notes)
            entry.templateExerciseID = old.templateExerciseID
            workout.entries.append(entry)
            for (j, s) in old.sortedSets.enumerated() {
                let set = SetEntry(order: j, type: s.type, weight: s.weight, reps: s.reps, distance: s.distance,
                                   seconds: s.seconds, restSeconds: s.restSeconds)
                set.templateSetID = s.templateSetID
                entry.sets.append(set)
            }
        }
    }

    /// Swaps the exercise of a workout entry, keeping its sets and rests. The entry stops pointing at the template
    /// rows of the exercise it replaced, so their values are never ticked in or merged under the new exercise.
    public static func replaceExercise(_ entry: WorkoutExercise, with exercise: Exercise) {
        guard entry.exercise !== exercise else { return }
        entry.exercise = exercise
        entry.templateExerciseID = nil
        for set in entry.sets { set.templateSetID = nil }
    }

    /// Placeholder (tick-without-typing value) for one set: its OWN template set's values when it came from one that
    /// still has values, else last time's set at the same position (the "Previous" column). Tied to the set, so
    /// deleting another set or repeating an exercise in the template never hands it a neighbour's values.
    /// Phone, "complete unfinished", watch and lock screen all use this.
    public static func placeholder(for set: SetEntry, template: WorkoutTemplate?,
                                   previous: [SetEntry]) -> (weight: Double?, reps: Int?) {
        if let id = set.templateSetID,
           let t = template?.exercises.lazy.flatMap(\.sets).first(where: { $0.uid == id }),
           t.weight != nil || t.reps != nil {
            return (t.weight, t.reps)
        }
        guard let index = set.workoutExercise?.sortedSets.firstIndex(where: { $0.id == set.id }),
              index < previous.count else { return (nil, nil) }
        return (previous[index].weight, previous[index].reps)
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
    /// whether something would change, touching neither the template nor the workout).
    /// - A completed set whose origin still exists copies weight, reps, seconds, rest and type onto that template set.
    /// - An origin deleted from the template meanwhile (set or exercise) is skipped, never re-added.
    /// - Completed sets without an origin are appended after the exercise's last template set; an exercise without an
    ///   origin (added, or replaced by another exercise) is appended as a new template exercise. The new template ids
    ///   are written back onto the workout, so merging again or a later "Perform again" maps them instead of appending.
    /// - Nothing is ever removed or reordered; unchecked, discarded and deleted sets leave the template as it was.
    /// - A workout with no origins at all (imported, legacy, or "Perform again" of one) is left alone.
    @discardableResult
    public static func mergeIntoTemplate(_ workout: Workout, into template: WorkoutTemplate, apply: Bool = true) -> Bool {
        let entries = workout.sortedEntries
        guard entries.contains(where: { $0.templateExerciseID != nil }) else { return false }
        var byID: [UUID: TemplateExercise] = [:]
        for te in template.exercises { if let id = te.uid { byID[id] = te } }
        var changed = false
        var nextExerciseOrder = (template.exercises.map(\.order).max() ?? -1) + 1
        for entry in entries {
            let done = entry.sortedSets.filter(\.isCompleted)
            guard !done.isEmpty else { continue }
            var target: TemplateExercise?
            if let eid = entry.templateExerciseID {
                guard let te = byID[eid] else { continue } // deleted from the template meanwhile
                if te.exercise?.persistentModelID == entry.exercise?.persistentModelID { target = te }
            }
            guard let te = target else {
                // Added during the workout, or replaced by another exercise: a new template exercise.
                changed = true
                guard apply else { continue }
                let nte = TemplateExercise(order: nextExerciseOrder, exercise: entry.exercise, notes: entry.notes)
                nextExerciseOrder += 1
                template.exercises.append(nte)
                entry.templateExerciseID = nte.uid
                for (i, s) in done.enumerated() {
                    let ts = templateSet(from: s, order: i)
                    nte.sets.append(ts)
                    s.templateSetID = ts.uid
                }
                continue
            }
            var setsByID: [UUID: TemplateSet] = [:]
            for ts in te.sets { if let id = ts.uid { setsByID[id] = ts } }
            var nextSetOrder = (te.sets.map(\.order).max() ?? -1) + 1
            for s in done {
                if let sid = s.templateSetID {
                    guard let t = setsByID[sid] else { continue } // deleted from the template meanwhile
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
                    let ts = templateSet(from: s, order: nextSetOrder)
                    nextSetOrder += 1
                    te.sets.append(ts)
                    s.templateSetID = ts.uid
                }
            }
        }
        return changed
    }

    private static func templateSet(from s: SetEntry, order: Int) -> TemplateSet {
        TemplateSet(order: order, type: s.type, weight: s.weight, reps: s.reps, seconds: s.seconds, restSeconds: s.restSeconds)
    }
}
