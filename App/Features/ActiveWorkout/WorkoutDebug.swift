#if DEBUG
import GymCore
import SwiftData
import SwiftUI

/// DEBUG launch argument `-gymlogScreen <name>` to reach workout states without tapping:
/// start, active, editing, activeResting, minimized, summary, paused (Start screen with one paused workout), activeDone (two sets done, no rest running),
/// activeLastSet (every set but the last done, no rest running: tick the last one, then Finish),
/// restToast (set 2 rests 4 s, so the "Rest complete" toast shows about 4 s after launch). Each discards any active and
/// paused workout, and (except start) starts the "Chest Press Machine" template.
enum WorkoutDebug {
    static var screen: String? { UserDefaults.standard.string(forKey: "gymlogScreen") }

    /// `-gymlogResetTemplate "<name>"` (UI tests): puts that template back to fixed values so a test never depends
    /// on what earlier runs merged into it: one exercise, 80x10 (rest 1:30), 90x9, 90x8, 90x8 (rest 1:40), all normal.
    @MainActor
    static func resetTemplate(context: ModelContext) {
        guard let name = UserDefaults.standard.string(forKey: "gymlogResetTemplate") else { return }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.name == name })
        d.fetchLimit = 1
        guard let template = try? context.fetch(d).first, let first = template.sortedExercises.first else { return }
        for te in template.exercises where te !== first { context.delete(te) }
        template.exercises.removeAll { $0 !== first }
        for s in first.sets { context.delete(s) }
        first.sets.removeAll()
        for (i, v) in [(80.0, 10, 90), (90, 9, 100), (90, 8, 100), (90, 8, 100)].enumerated() {
            first.sets.append(TemplateSet(order: i, weight: v.0, reps: v.1, restSeconds: v.2))
        }
        try? context.save()
    }

    @MainActor
    static func apply(session: WorkoutSession, context: ModelContext, tab: Binding<AppTab>) {
        // Settings is a sheet on Profile: a restored, expanded workout sheet would block it, so minimise the workout.
        if screen == "settings" || screen == "settingsData" { session.isExpanded = false }
        guard let screen, ["start", "active", "editing", "activeResting", "minimized", "summary", "restToast", "paused", "activeDone", "activeLastSet"].contains(screen) else { return }
        tab.wrappedValue = .start
        session.cancel()
        for paused in WorkoutPause.pausedWorkouts(in: context) { session.discardPaused(paused) }
        guard screen != "start" else { return }
        var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.name == "Chest Press Machine" })
        d.fetchLimit = 1
        guard let template = (try? context.fetch(d).first) ?? (try? context.fetch(FetchDescriptor<WorkoutTemplate>()).first) else { return }
        let workout = session.start(template: template, now: Date().addingTimeInterval(-185))
        let sets = workout.sortedEntries.flatMap(\.sortedSets)
        switch screen {
        case "activeDone":
            for set in sets.prefix(2) { session.toggleSetDone(set, now: Date().addingTimeInterval(-60)) }
            session.skipRest()
        case "activeLastSet":
            for set in sets.dropLast() { session.toggleSetDone(set, now: Date().addingTimeInterval(-60)) }
            session.skipRest()
        case "paused":
            for set in sets.prefix(2) { session.toggleSetDone(set, now: Date().addingTimeInterval(-60)) }
            session.pause()
        case "activeResting", "minimized":
            for set in sets.prefix(2) { session.toggleSetDone(set, now: Date().addingTimeInterval(-20)) }
            if screen == "minimized" { session.isExpanded = false }
        case "restToast":
            session.setRest(4, for: sets[1])
            for set in sets.prefix(2) { session.toggleSetDone(set) }
        case "summary":
            for set in sets { session.toggleSetDone(set) }
            session.finish(discardUnfinished: false)
        default: break
        }
    }
}
#endif
