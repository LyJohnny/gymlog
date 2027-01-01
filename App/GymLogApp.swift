import GymCore
import SwiftData
import SwiftUI

@main
struct GymLogApp: App {
    @State private var boot = AppBoot.shared
    @State private var backups = BackupCenter.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if let progress = backups.replaceProgress {
                    RestoringView(progress: progress)
                } else {
                    switch boot.state {
                    case let .ready(container, session):
                        RootView()
                            .environment(session)
                            .modelContainer(container)
                    case let .failed(message):
                        StoreErrorView(message: message) { boot.reopen() }
                    }
                }
            }
            .preferredColorScheme(.dark)
            .accentPalette(.sky)
        }
    }
}

/// The open store and its session, or why it could not be opened (shown instead of crashing at every launch).
@MainActor @Observable
final class AppBoot {
    static let shared = AppBoot()
    private(set) var state = Boot.open()

    /// After a failed open, and after a restored backup replaced everything: new container, new session, new screens.
    func reopen() {
        if case let .ready(_, old) = state { old.retire() }
        state = Boot.open()
    }
}

enum Boot {
    case ready(ModelContainer, WorkoutSession)
    case failed(String)

    /// Backs up the store when this is a new build, then opens it. Never deletes, resets or moves the store file.
    @MainActor static func open() -> Boot {
        #if DEBUG
        LaunchTrace.watchMainThread()
        LaunchTrace.mark("open: start")
        #endif
        AppStore.backupBeforeOpen()
        #if DEBUG
        LaunchTrace.mark("open: file copy checked")
        #endif
        do {
            let container = try AppStore.makeContainer()
            #if DEBUG
            LaunchTrace.mark("open: container")
            #endif
            SharedStoreAccess.isReplacing = false
            SharedStoreAccess.appContainer = container // lock-screen intents write through the app's main context
            let session = WorkoutSession(context: container.mainContext)
            #if DEBUG
            LaunchTrace.mark("open: session")
            #endif
            // Here, not when a screen appears: iOS also starts the app in the background. Both take the new store when a
            // restored backup reopens it.
            PhoneWatchBridge.shared.start(session: session)
            BackupCenter.shared.start(container: container)
            #if DEBUG
            LaunchTrace.mark("open: bridge + backups")
            #endif
            return .ready(container, session)
        } catch {
            NSLog("[store] open failed: \(error)")
            return .failed(error.localizedDescription + "\n\n" + String(describing: error))
        }
    }
}
