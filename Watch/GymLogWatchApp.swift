import GymCore
import SwiftUI

@main
struct GymLogWatchApp: App {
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

/// Templates when idle; the rest screen while resting; otherwise the current set.
struct WatchRootView: View {
    @State private var store = WatchStore.shared
    @State private var workout = WorkoutManager.shared

    var body: some View {
        Group {
            if store.snapshot.active == nil {
                TemplateListView(store: store)
            } else if let rest = store.snapshot.rest, rest.remaining() > 0 {
                RestView(store: store, rest: rest, heartRate: workout.heartRate)
            } else {
                ActiveSetView(store: store, heartRate: workout.heartRate)
            }
        }
        .onChange(of: store.snapshot.active?.id, initial: true) {
            #if DEBUG
            if WatchDebug.isAutomated { return }
            #endif
            WorkoutManager.shared.sync(workoutID: store.snapshot.active?.id, startedAt: store.snapshot.active?.startedAt)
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
