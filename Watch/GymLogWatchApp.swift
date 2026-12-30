import GymCore
import HealthKit
import SwiftUI
import WatchKit

/// Health sessions belong here, not to a screen: the phone can start one while no screen exists.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() { WorkoutManager.shared.launch() }

    /// The phone called `startWatchApp` (a workout began there).
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) { WorkoutManager.shared.woken() }

    func handleActiveWorkoutRecovery() { WorkoutManager.shared.crashReported() }
}

@main
struct GymLogWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate

    init() {
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "gymlogWatchScreen"), let snap = WatchDebug.snapshot(for: screen) {
            WatchStore.shared.loadDemo(snap)
            return
        }
        #endif
        WatchStore.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .preferredColorScheme(.dark)
                .tint(WatchTheme.accent)
        }
    }
}

/// Templates when idle; the rest screen while resting, "Rest over" for a moment at its end; otherwise the current set.
struct WatchRootView: View {
    @State private var store = WatchStore.shared
    @State private var workout = WorkoutManager.shared
    @Environment(\.scenePhase) private var scenePhase

    private var heartRate: Double? {
        #if DEBUG
        if let demo = WatchDebug.heartRate { return demo }
        #endif
        return workout.heartRate
    }

    var body: some View {
        Group {
            if store.snapshot.active == nil {
                TemplateListView(store: store)
            } else if store.showsRestOver {
                RestOverView(store: store)
            } else if let rest = store.snapshot.rest, !rest.isFinished() {
                RestView(store: store, rest: rest, heartRate: heartRate)
            } else {
                ActiveSetView(store: store, heartRate: heartRate)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.showsRestOver)
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active else { return }
            store.becameActive()
            workout.becameActive()
        }
        #if DEBUG
        // `-gymlogWatchAutoStart YES`: start the first template once a fresh phone snapshot arrives (round-trip test).
        .onChange(of: store.snapshot.generatedAt) {
            guard !WatchDebug.autoStarted, let id = store.snapshot.templates.first?.id, store.snapshot.active == nil,
                  UserDefaults.standard.bool(forKey: "gymlogWatchAutoStart") else { return }
            WatchDebug.autoStarted = true
            store.send(.startTemplate(id: id))
        }
        #endif
    }
}
