import GymCore
import SwiftData
import SwiftUI

@main
struct GymLogApp: App {
    let container: ModelContainer
    @State private var session: WorkoutSession

    init() {
        let container: ModelContainer
        do { container = try GymStore.makeContainer() } catch { fatalError("Could not open the GymLog store: \(error)") }
        self.container = container
        SharedStoreAccess.appContainer = container // lock-screen intents write through the app's main context
        _session = State(initialValue: WorkoutSession(context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .task { PhoneWatchBridge.shared.start(session: session) }
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .modelContainer(container)
    }
}
