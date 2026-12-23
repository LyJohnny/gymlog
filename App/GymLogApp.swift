import GymCore
import SwiftData
import SwiftUI

@main
struct GymLogApp: App {
    /// The open store and its session, or why it could not be opened (shown instead of crashing at every launch).
    @State private var boot = Boot.open()

    var body: some Scene {
        WindowGroup {
            Group {
                switch boot {
                case let .ready(container, session):
                    RootView()
                        .environment(session)
                        .modelContainer(container)
                case let .failed(message):
                    StoreErrorView(message: message) { boot = Boot.open() }
                }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.accent)
        }
    }
}

enum Boot {
    case ready(ModelContainer, WorkoutSession)
    case failed(String)

    /// Backs up the store when this is a new build, then opens it. Never deletes, resets or moves the store file.
    @MainActor static func open() -> Boot {
        AppStore.backupBeforeOpen()
        do {
            let container = try AppStore.makeContainer()
            SharedStoreAccess.appContainer = container // lock-screen intents write through the app's main context
            let session = WorkoutSession(context: container.mainContext)
            PhoneWatchBridge.shared.start(session: session)
            return .ready(container, session)
        } catch {
            NSLog("[store] open failed: \(error)")
            return .failed(error.localizedDescription + "\n\n" + String(describing: error))
        }
    }
}
