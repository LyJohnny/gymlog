#if DEBUG
import Foundation
import GymCore

/// `-gymlogWatchScreen templates|set|rest`: canned snapshots for screenshots (no phone needed).
enum WatchDebug {
    @MainActor static var autoStarted = false

    /// Screenshot or round-trip runs: skip the notification and HealthKit permission sheets (nobody can tap them).
    static var isAutomated: Bool {
        let d = UserDefaults.standard
        return d.string(forKey: "gymlogWatchScreen") != nil || d.bool(forKey: "gymlogWatchAutoStart") || d.bool(forKey: "gymlogWatchNoPrompts")
    }

    static func snapshot(for screen: String, now: Date = Date()) -> WatchSnapshot? {
        let templates: [WatchSnapshot.Template] = [
            .init(id: UUID(), name: "Chest Press", summary: "Chest Press (Machine)", lastPerformedAt: now.addingTimeInterval(-2 * 86400)),
            .init(id: UUID(), name: "Lat Pulldown", summary: "Lat Pulldown (Cable)", lastPerformedAt: now.addingTimeInterval(-3 * 86400)),
            .init(id: UUID(), name: "Arms", summary: "Bicep Curl (Dumbbell), Triceps Pushdown (Cable)", lastPerformedAt: now.addingTimeInterval(-6 * 86400)),
            .init(id: UUID(), name: "Leg Press", summary: "Leg Press", lastPerformedAt: nil),
        ]
        let s1 = UUID(), s2 = UUID()
        let active = WatchSnapshot.ActiveWorkout(id: UUID(), name: "Chest Press", startedAt: now.addingTimeInterval(-600), exercises: [
            .init(name: "Chest Press (Machine)", weightStep: 5, sets: [
                .init(id: s1, order: 0, weight: 90, reps: 9, placeholderWeight: 90, placeholderReps: 9, isDone: true, restSeconds: 90),
                .init(id: s2, order: 1, placeholderWeight: 90, placeholderReps: 8, restSeconds: 100),
                .init(id: UUID(), order: 2, placeholderWeight: 90, placeholderReps: 8, restSeconds: 100),
                .init(id: UUID(), order: 3, placeholderWeight: 85, placeholderReps: 8, restSeconds: 0),
            ]),
        ])
        var snap = WatchSnapshot(templates: templates, generatedAt: now)
        switch screen {
        case "templates": return snap
        case "set":
            snap.active = active
            return snap
        case "rest":
            snap.active = active
            return snap.applying(WatchCommand(.completeSet(workoutID: active.id, setID: s2, weight: nil, reps: nil)), now: now.addingTimeInterval(-37))
        default: return nil
        }
    }
}
#endif
