#if DEBUG
import Foundation
import GymCore

/// `-gymlogWatchScreen templates|empty|set|done|rest|rest10|restend`: canned snapshots for screenshots (no phone needed).
/// `restend` has 3 s of rest left; `-gymlogWatchHold YES` keeps the "Rest over" moment up.
enum WatchDebug {
    @MainActor static var autoStarted = false

    /// Screenshot or round-trip runs: skip the notification and HealthKit permission sheets (nobody can tap them).
    static var isAutomated: Bool {
        let d = UserDefaults.standard
        return d.string(forKey: "gymlogWatchScreen") != nil || d.bool(forKey: "gymlogWatchAutoStart") || d.bool(forKey: "gymlogWatchNoPrompts")
    }

    /// `-gymlogWatchBPM 128`: a heart rate without HealthKit.
    static var heartRate: Double? { UserDefaults.standard.object(forKey: "gymlogWatchBPM") == nil ? nil : UserDefaults.standard.double(forKey: "gymlogWatchBPM") }

    static var holdsRestOver: Bool { UserDefaults.standard.bool(forKey: "gymlogWatchHold") }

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
        case "empty": return WatchSnapshot(generatedAt: now)
        case "done":
            snap.active = active
            for i in active.exercises[0].sets.indices { snap.active?.exercises[0].sets[i].isDone = true }
            return snap
        case "set":
            snap.active = active
            return snap
        case "rest", "rest10", "restend":
            snap.active = active
            let ago: TimeInterval = screen == "restend" ? 97 : screen == "rest" ? 37 : 0
            snap = snap.applying(WatchCommand(.completeSet(workoutID: active.id, setID: s2, weight: nil, reps: nil)), now: now.addingTimeInterval(-ago))
            if screen == "rest10" { snap.rest = snap.rest?.adjusted(by: 530, now: now) }
            return snap
        default: return nil
        }
    }
}
#endif
