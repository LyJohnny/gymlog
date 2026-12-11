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
                RootTabs(tab: $tab, showsMiniBar: session.activeWorkout != nil && session.presentedSummary == nil)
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
            case "profile", "measure", "measureDetail", "muscles", "profilePRs", "profileParts", "profileTop", "profileBottom",
                 "settings", "settingsData", "settingsVideo": tab = .profile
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

/// The four root screens as side-by-side pages (`TabPager`: each keeps its scroll position and navigation path,
/// swipe sideways to move between them) above the app's own flat bar (`GymTabBar`, after the Claude iOS app), with
/// the "now playing" workout bar as a compact row just above it while a workout is minimised. Both sit on the app
/// background; the pages end above them (extra bottom safe area = their measured height).
private struct RootTabs: View {
    @Binding var tab: AppTab
    let showsMiniBar: Bool

    @State private var pager = TabPagerModel()
    @State private var barsHeight: CGFloat = GymTabBar.height
    @State private var pageWidth: CGFloat = 402
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        TabPager(selection: $tab, model: pager, bottomInset: barsHeight) { t, active in
            AnyView(screen(t)
                .environment(\.isActiveTab, active)
                .environment(session)
                .modelContext(context)
                .tint(Theme.accent))
        }
        .ignoresSafeArea()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = max($0, 1) }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                if showsMiniBar {
                    WorkoutMiniBar()
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                GymTabBar(selection: tab, model: pager, pageWidth: pageWidth) { t in
                    pager.jump()
                    tab = t
                }
            }
            .background(Theme.bg.ignoresSafeArea(edges: .bottom))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barsHeight = $0 }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: showsMiniBar)
            // The keyboard covers the bars instead of lifting them.
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onChange(of: tab) {
            Haptics.selection()
            // A field focused on the page that left (History or Exercises search) must not keep the keyboard up.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    @ViewBuilder private func screen(_ t: AppTab) -> some View {
        switch t {
        case .profile: ProfileView()
        case .history: HistoryView()
        case .start: StartView()
        case .exercises: ExercisesView()
        }
    }
}
