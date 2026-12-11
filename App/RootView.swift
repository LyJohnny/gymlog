import GymCore
import SwiftData
import SwiftUI

enum AppTab: Hashable { case profile, history, start, exercises }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @State private var tab: AppTab = .start
    @State private var importer = FirstLaunchImport()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var session = session
        Group {
            if importer.isRunning {
                ImportProgressView(progress: importer.progress)
            } else if let error = importer.error {
                ImportFailedView(message: error, retry: {
                    Task { await importer.runIfNeeded(container: context.container) }
                }, skip: importer.canSkip ? { importer.skip(container: context.container) } : nil)
            } else {
                TabView(selection: $tab) {
                    Tab("Profile", systemImage: "person.fill", value: .profile) { ProfileView() }
                    Tab("History", systemImage: "clock.fill", value: .history) { HistoryView() }
                    Tab("Start Workout", systemImage: "plus", value: .start) { StartView() }
                    Tab("Exercises", systemImage: "dumbbell.fill", value: .exercises) { ExercisesView() }
                }
                .modifier(WorkoutMiniBarAccessory(isEnabled: session.activeWorkout != nil && session.presentedSummary == nil) {
                    WorkoutMiniBar()
                })
                .sheet(isPresented: sheetBinding) {
                    WorkoutSheet()
                }
                .overlay { ToastOverlay() }
            }
        }
        .background(Theme.bg)
        .overlay(alignment: .top) { SaveErrorBanner() }
        .task {
            #if DEBUG
            MediaDebug.apply(context: context)
            #endif
            await importer.runIfNeeded(container: context.container)
            // Decode the exercise how-to JSON off the main thread before the first thumbnail needs it.
            Task.detached(priority: .utility) { _ = MediaLibrary.media }
            #if DEBUG
            switch WorkoutDebug.screen {
            case "profile", "measure", "measureDetail": tab = .profile
            case "history": tab = .history
            case "start": tab = .start
            case "exercises": tab = .exercises
            default: break
            }
            WorkoutDebug.resetTemplate(context: context)
            WorkoutDebug.apply(session: session, context: context, tab: $tab)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.reloadRestTimerFromStore() }
            // Keypad digits are kept in memory until focus moves (`setWeight(commit: false)`): leaving the app saves them.
            if phase != .active { session.commitPendingEdits() }
        }
    }

    /// The workout sheet is up while a workout is active and expanded, or while its summary shows. Swiping it down
    /// minimises the workout (or closes the summary).
    private var sheetBinding: Binding<Bool> {
        Binding {
            (session.activeWorkout != nil && session.isExpanded) || session.presentedSummary != nil
        } set: { shown in
            guard !shown else { return }
            if session.presentedSummary != nil { session.dismissSummary() } else { session.isExpanded = false }
        }
    }
}

/// `tabViewBottomAccessory` that can be hidden (iOS 26.1+ API; on 26.0 it is always attached but empty when disabled).
private struct WorkoutMiniBarAccessory<Bar: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) { bar() }
        } else {
            content.tabViewBottomAccessory { if isEnabled { bar() } }
        }
    }
}
