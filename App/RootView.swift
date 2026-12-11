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

/// The four root screens (each keeps its state and scroll position) above the app's own tab bar, with the "now playing" workout bar on top of it while a workout is minimised.
private struct RootTabs: View {
    @Binding var tab: AppTab
    let showsMiniBar: Bool

    /// Height of the mini bar + tab bar, measured; the screens get it as bottom safe-area padding.
    @State private var barHeight: CGFloat = 52
    /// Sideways offset of the screens while a tab swipe is under the finger or sliding in.
    @State private var dragX: CGFloat = 0
    @State private var width: CGFloat = 390
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A system TabView with its own bar hidden keeps each screen's state and keeps the other tabs out of the
        // accessibility tree (a hand-made ZStack of opacity-0 screens left their lists visible to VoiceOver and UI
        // tests). No bottom accessory is used. The app's bar is drawn on top; screens get its height as padding.
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                ForEach(AppTab.allCases, id: \.self) { t in
                    screen(t)
                        .safeAreaPadding(.bottom, barHeight)
                        .toolbar(.hidden, for: .tabBar)
                        .tag(t)
                }
            }
            .offset(x: dragX)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            .gesture(TabSwipeGesture(onChanged: dragChanged, onEnded: dragEnded))
            VStack(spacing: 0) {
                if showsMiniBar { WorkoutMiniBar().transition(.move(edge: .bottom).combined(with: .opacity)) }
                GymTabBar(selection: $tab)
            }
            .background(Theme.bg.ignoresSafeArea(edges: .bottom))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: showsMiniBar)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    // MARK: Swipe between tabs

    private static let slideBack = Animation.spring(response: 0.3, dampingFraction: 0.85)

    /// The screen follows the finger; past either end it moves a third as far (rubber band). Reduce Motion: no follow.
    private func dragChanged(_ t: CGFloat) {
        guard !reduceMotion else { return }
        dragX = tab.neighbour(t < 0 ? 1 : -1) == nil ? t / 3 : t
    }

    /// A quarter of the width, or a flick, moves to the neighbour: the old screen slides out, the new one slides in
    /// from the same side. Otherwise the screen springs back.
    private func dragEnded(_ t: CGFloat, _ v: CGFloat) {
        let step = t < 0 ? 1 : -1
        let flick = abs(v) > 500 && (v < 0) == (t < 0)
        guard t != 0, abs(t) > width * 0.25 || flick, let next = tab.neighbour(step) else {
            withAnimation(Self.slideBack) { dragX = 0 }
            return
        }
        Haptics.selection()
        guard !reduceMotion else { dragX = 0; tab = next; return }
        withAnimation(.easeIn(duration: 0.12)) {
            dragX = -CGFloat(step) * width
        } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                tab = next
                dragX = CGFloat(step) * width
            }
            withAnimation(Self.slideBack) { dragX = 0 }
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
