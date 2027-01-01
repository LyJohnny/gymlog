import GymCore
import SwiftData
import SwiftUI

/// Content of the workout sheet: the active workout, or the summary right after Finish.
struct WorkoutSheet: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let summary = session.presentedSummary {
                FinishSummaryView(summary: summary)
                    // Finish (pass 10, as in the reference): the workout shrinks and fades into the history card
                    // (~170 ms) while the summary appears around it; the card then pops to full size and the stars
                    // burst (FinishSummaryView). Reduce Motion: a plain cross-fade.
                    .transition(.opacity)
            } else if let workout = session.activeWorkout {
                ActiveWorkoutView(workout: workout)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.55, anchor: UnitPoint(x: 0.5, y: 0.62)).combined(with: .opacity)))
            } else {
                Theme.bg
            }
        }
        .overlay { ToastOverlay() }
        .overlay(alignment: .top) { SaveErrorBanner(topInset: 64) }
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bg)
        .preferredColorScheme(.dark)
        .accentPalette(.sky) // the workout is always the Start colour, whichever tab is behind it
    }
}

/// UI state of the active workout screen shared by the rows, keypad and timer panel.
@MainActor @Observable
final class WorkoutScreenState {
    /// The focused number pill (custom keypad is up), nil = none.
    var focus: SetField?
    /// Set by the check button when it clears `focus` itself: that focus change has nothing to save but the tick,
    /// whose own save is already due (fixed deadline, ~0.3 s), so it does not save again inside the tick animation.
    @ObservationIgnored var focusClearedByTick = false
    var editor: KeypadEditor?
    var showsRPE = false
    /// Timer panel opened with the header button.
    var timerPanelRequested = false
    /// Timer panel hidden by the user during the current rest.
    var timerPanelHidden = false
    /// Small phone with the keypad or timer panel up: the muscle figures fold to their one-line form for the rest of
    /// this workout (opening and closing them around every rest would move the sets each time). The remembered setting
    /// is not touched, and the chevron opens them again.
    var figuresFolded = false
    /// He opened the figures himself after they were folded: not folded again.
    @ObservationIgnored var figuresReopened = false
}

struct ActiveWorkoutView: View {
    @Environment(WorkoutSession.self) private var session
    let workout: Workout
    @State private var screen = WorkoutScreenState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var askFinish = false
    /// "End at last set" or "End now", asked when the workout was forgotten.
    @State private var askEnd = false
    @State private var forgottenEnd: ForgottenWorkout.End?
    @State private var discardsUnfinished = false
    @State private var askCancel = false
    @State private var renaming = false
    @State private var nameDraft = ""
    @State private var adjustingTimes = false
    @State private var editingNote = false
    @State private var addingExercises = false
    @FocusState private var noteFocused: Bool
    /// The title block scrolled under the header: Strong then shows the elapsed time in the header and a hairline.
    @State private var scrolled = false
    @State private var screenHeight: CGFloat = 0

    /// What the set that must stay in view depends on: the focused field, or the set after the running rest.
    private struct WorkingSet: Equatable {
        var focusedSet: UUID?
        var panelUp: Bool
        var restStartedAt: Date?
    }

    /// Under this the header, title, figures and a bottom panel leave no room for a set row (every phone up to the
    /// 812 pt ones; 844 pt and taller keep their figures).
    private static let tightHeight: CGFloat = 740

    private var timerPanelVisible: Bool {
        screen.timerPanelRequested || (session.restTimer != nil && !screen.timerPanelHidden)
    }

    private var showsHeaderCountdown: Bool { session.restTimer != nil && !timerPanelVisible }

    /// Unticked sets with numbers in them (typed, or the template's / last time's). Blank ones are dropped at Finish
    /// without asking.
    private var hasUnfinishedSets: Bool {
        workout.entries.contains { $0.sets.contains { !$0.isCompleted && !WorkoutLogic.isBlank($0, placeholder: session.placeholder(for: $0)) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                List {
                    titleSection
                    WorkoutMuscleStrip(workout: workout, screen: screen).plainRow()
                    ForEach(Array(workout.sortedEntries.enumerated()), id: \.element.id) { index, entry in
                        ExerciseSection(entry: entry, index: index, screen: screen)
                    }
                    footer
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 0)
                // Return adds a line to a note, so scrolling is how its keyboard goes away.
                .scrollDismissesKeyboard(.immediately)
                // The sheet can come up with a rest already running (expanded from the mini row, relaunch).
                .onAppear { DispatchQueue.main.async { showWorkingSetOnOpen(proxy) } }
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 90 } action: { _, new in
                    scrolled = new
                }
                .onChange(of: screen.focus) { _, _ in
                    // Keypad digits stay in memory while one field is focused; moving on (Next, another field,
                    // hide) saves them once, together with a tick still waiting for its deferred save. The check
                    // button's own clear is covered by the tick's save (`focusClearedByTick`).
                    if screen.focusClearedByTick { screen.focusClearedByTick = false } else { session.commitPendingEdits() }
                }
                .onChange(of: WorkingSet(focusedSet: screen.focus?.setID, panelUp: screen.focus != nil || timerPanelVisible,
                                         restStartedAt: session.restTimer?.startedAt)) { old, now in
                    // A rest that ends while he is typing or looking elsewhere moves nothing.
                    let restEnded = old.restStartedAt != nil && now.restStartedAt == nil && old.focusedSet == now.focusedSet
                    if now.panelUp, !restEnded { keepWorkingSetVisible(proxy) }
                }
            }
            bottomPanel
        }
        // A rest starting or ending however it happens (tick, Skip, +/- to zero, running out, lock screen): the bar
        // and the timer panel move instead of popping.
        .animation(Motion.restIn(reduceMotion), value: session.restTimer == nil)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { screenHeight = $0 }
        .screenBackground()
        #if DEBUG
        .onAppear {
            guard WorkoutDebug.screen == "editing", let set = workout.sortedEntries.first?.sortedSets.dropFirst().first else { return }
            screen.editor = KeypadEditor(kind: .reps, weight: set.weight, reps: set.reps, unit: .current)
            screen.focus = SetField(setID: set.id, kind: .reps)
        }
        #endif
        .onChange(of: session.restTimer?.startedAt){ _, _ in
            screen.timerPanelHidden = false
            screen.timerPanelRequested = false
        }
        .onChange(of: noteFocused) { _, focused in if focused { screen.focus = nil } }
        .onDisappear { session.commitPendingEdits() }
        // Ask for rest-alert permission when a workout starts, not in the middle of the first set (S4).
        .task { await RestNotifications.requestPermissionIfNeeded() }
        .appPrompt(isPresented: $askFinish, .finishWorkout { finishOrAskEnd(discard: $0) })
        .appPrompt(isPresented: $askEnd, forgottenEnd.map { endPrompt($0) })
        .appPrompt(isPresented: $askCancel, AppPrompt(
            title: "Cancel Workout?",
            message: "Are you sure you want to cancel this workout? All progress will be lost.",
            actions: [.init(title: "Discard Workout", role: .destructive, identifier: "confirmCancelWorkout") { session.cancel() },
                      .init(title: "Keep Going", role: .cancel)]))
        .alert("Workout name", isPresented: $renaming) {
            TextField("Name", text: $nameDraft)
            Button("Save") { session.rename(nameDraft) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $adjustingTimes) { AdjustTimesSheet(workout: workout) }
        .sheet(isPresented: $addingExercises) {
            ExercisePickerView(title: "Add Exercises", multiple: true) { picked in
                Motion.perform(reduceMotion) { for exercise in picked { session.addExercise(exercise) } }
            }
        }
    }

    // MARK: Keeping the set in view

    /// The set he is on: the focused one, else the next unticked set after the one that started the rest, else the first
    /// unticked set of the workout.
    private var workingSetID: UUID? {
        if let focus = screen.focus { return focus.setID }
        let sets = workout.sortedEntries.flatMap(\.sortedSets)
        let start = sets.firstIndex { $0.id == session.restTimer?.setID } ?? 0
        return (sets[start...].first { !$0.isCompleted } ?? sets.first { !$0.isCompleted })?.id
    }

    /// The keypad or timer panel came up, or moved on to another set: fold the figures if the phone is small, then
    /// scroll by the least that shows the whole row (nothing moves when it is already in view).
    private func keepWorkingSetVisible(_ proxy: ScrollViewProxy) {
        // The keypad takes its space at once; the timer panel slides in (`Motion.restIn`) and the list only has its final
        // height at the end of that.
        let slide = screen.focus == nil ? 0.2 : 0
        if isTight, !screen.figuresFolded, !screen.figuresReopened {
            DispatchQueue.main.asyncAfter(deadline: .now() + slide) {
                withAnimation(reduceMotion ? nil : WorkoutMuscleStrip.fold) { screen.figuresFolded = true }
                // The rows ride up with the fold, so scroll only once it is done (0.22 s; scrolling from `withAnimation`'s
                // completion left the row covered).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { scrollToWorkingSet(proxy) }
            }
            return
        }
        DispatchQueue.main.async { scrollToWorkingSet(proxy) }
        if slide > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + slide) { scrollToWorkingSet(proxy) } }
    }

    /// Same as `keepWorkingSetVisible` when the sheet comes up: the figures are already folded as it slides in; the list
    /// only scrolls to a row once it has laid out, so that follows a moment later.
    private func showWorkingSetOnOpen(_ proxy: ScrollViewProxy) {
        guard timerPanelVisible else { return }
        if isTight { screen.figuresFolded = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { scrollToWorkingSet(proxy) }
    }

    private var isTight: Bool { screenHeight > 0 && screenHeight < Self.tightHeight }

    private func scrollToWorkingSet(_ proxy: ScrollViewProxy) {
        guard screen.focus != nil || timerPanelVisible, let id = workingSetID else { return }
        withAnimation(Motion.state(reduceMotion)) { proxy.scrollTo(id) }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button {
                let visible = screen.focus == nil && timerPanelVisible
                screen.focus = nil
                screen.timerPanelRequested = !visible
                screen.timerPanelHidden = visible
            } label: {
                // The countdown shows here only while the timer panel is down (keypad up, or hidden): with the panel up
                // its big clock and the rest bar already show it.
                if let timer = session.restTimer, showsHeaderCountdown {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        HStack(spacing: 5) {
                            Image(systemName: "timer").font(.system(size: 15, weight: .semibold))
                            Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
                        }
                        .appFont(17, .semibold, mono: true)
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(Theme.tabAccent, in: Capsule())
                        .headerTarget()
                        // Spoken from inside the timeline, so the time read out is the current one.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Rest timer")
                        .accessibilityValue("\(Fmt.clock(timer.remaining(at: context.date).rounded(.up))) remaining")
                    }
                } else {
                    Image(systemName: "timer")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 40, height: 40)
                        .background(Theme.field, in: Circle())
                        .headerTarget()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Rest timer")
                        .accessibilityValue(session.restTimer.map { "\(Fmt.clock($0.remaining(at: Date()).rounded(.up))) remaining" } ?? "")
                }
            }
            .buttonStyle(.pressable)
            // The 40 pt circle has a 44 pt target; its place in the header stays the same.
            .padding(.horizontal, showsHeaderCountdown ? 0 : -2)
            .accessibilityHint(timerPanelVisible ? "Hides the timer controls" : "Shows the timer controls")
            .accessibilityIdentifier("timerButton")
            Spacer()
            if scrolled {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Fmt.clock(workout.duration(now: session.plannedEnd ?? context.date)))
                        .appFont(17, .medium, mono: true)
                        .foregroundStyle(Theme.textDim)
                }
                .transition(.opacity)
                Spacer()
            }
            Button { pause() } label: {
                Image(systemName: "pause.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 40, height: 40)
                    .background(Theme.field, in: Circle())
                    .headerTarget()
            }
            .buttonStyle(.pressable)
            .padding(.horizontal, -2)
            .accessibilityLabel("Pause workout")
            .accessibilityHint("Saves it on the Start screen so you can do another workout and come back")
            .accessibilityIdentifier("pauseButton")
            Button {
                screen.focus = nil
                // Blank sets are dropped silently only when something was done; with nothing ticked the usual prompt asks
                // first, so a workout (and notes typed in it) is never thrown away by one tap.
                let anyDone = workout.entries.contains { $0.sets.contains(where: \.isCompleted) }
                if hasUnfinishedSets { askFinish = true } else { finishOrAskEnd(discard: anyDone) }
            } label: {
                // Drawn inside the label: outside it, only the word took taps, not the green capsule.
                Text("Finish")
                    .appFont(17, .semibold)
                    .foregroundStyle(Theme.onGood)
                    .frame(width: 78, height: 36)
                    .background(Theme.good, in: Capsule())
                    .headerTarget()
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("finishButton")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
        // Fixed-size bar buttons ("Finish" is 78 pt wide): text grows to xxLarge, then stays so it never truncates.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.cardBorder).frame(height: 1).opacity(scrolled ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.15), value: scrolled)
    }

    // MARK: Title

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(workout.name).appFont(24, .bold).lineLimit(3)
                Menu {
                    Button("Edit Workout Name", systemImage: "pencil") { nameDraft = workout.name; renaming = true }
                    Button("Adjust Start/End Time", systemImage: "clock.arrow.circlepath") { adjustingTimes = true }
                    Button(workout.notes.isEmpty ? "Add Note" : "Edit Note", systemImage: "note.text") {
                        Motion.perform(reduceMotion) { editingNote = true }
                        noteFocused = true
                    }
                    Button("Pause Workout", systemImage: "pause.circle") { pause() }
                } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
                .padding(.vertical, -10)
                .accessibilityLabel("Workout options")
            }
            // Date and elapsed on one line, no icons: "Dec 10 · 3:10".
            TimelineView(.periodic(from: .now, by: 1)) { context in
                (Text(workout.startedAt.formatted(.dateTime.month(.abbreviated).day())) + Text("  ·  ")
                 + Text(Fmt.clock(workout.duration(now: session.plannedEnd ?? context.date))).monospacedDigit())
                    .appFont(15)
                    .foregroundStyle(Theme.textDim)
            }
            if editingNote || !workout.notes.isEmpty {
                TextField("Workout note", text: Binding(get: { workout.notes }, set: { session.setNotes($0) }), axis: .vertical)
                    .focused($noteFocused)
                    .appFont(15)
                    .insetField(padding: 10)
                    .onSubmit { editingNote = false }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .plainRow()
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 12) {
            Button("Add Exercises") { screen.focus = nil; addingExercises = true }
                .buttonStyle(.primary(.tint))
                .accessibilityIdentifier("addExercises")
            Button("Cancel Workout") { screen.focus = nil; askCancel = true }
                .multilineTextAlignment(.center)
                .buttonStyle(.primary(.plainDanger))
                .accessibilityIdentifier("cancelWorkout")
        }
        .padding(.horizontal, 16)
        .padding(.top, 28)
        .padding(.bottom, 40)
        .plainRow()
    }

    // MARK: Bottom panel

    @ViewBuilder private var bottomPanel: some View {
        if screen.focus != nil {
            WorkoutKeypad(workout: workout, screen: screen)
                .transition(.move(edge: .bottom))
        } else if timerPanelVisible {
            TimerPanel(screen: screen)
                .transition(.move(edge: .bottom))
        }
    }

    private func pause() {
        screen.focus = nil
        session.pause()
    }

    private func finish(discard: Bool, endNow: Bool = false) {
        screen.focus = nil
        withAnimation(Motion.finish(reduceMotion)) { _ = session.finish(discardUnfinished: discard, endNow: endNow) }
    }

    private func finishOrAskEnd(discard: Bool) {
        // Nothing ticked and nothing completed: the workout is thrown away, there is no end to choose.
        let keepsSets = !discard || workout.entries.contains { $0.sets.contains(where: \.isCompleted) }
        guard keepsSets, let end = session.forgottenEnd() else { return finish(discard: discard) }
        forgottenEnd = end
        discardsUnfinished = discard
        askEnd = true
    }

    private func endPrompt(_ end: ForgottenWorkout.End) -> AppPrompt {
        let what = end.isSet ? "set" : "change"
        let onDay = Calendar.current.isDateInToday(end.date) ? "" : "on \(end.date.formatted(.dateTime.month(.abbreviated).day()))"
        let time = end.date.formatted(date: .omitted, time: .shortened)
        // He came back after the break and ticked more: those sets stay, only the end is in question.
        let later = workout.entries.flatMap(\.sets).contains { ($0.completedAt ?? .distantPast) > end.date }
        return AppPrompt(title: "When did you finish?",
                         message: later ? "You stopped for more than 3 hours after \(time)\(onDay.isEmpty ? "" : " " + onDay). Sets you ticked later stay in the workout."
                             : "Your last \(what) was \(onDay.isEmpty ? "" : onDay + ", ")more than 3 hours ago.",
                         actions: [.init(title: later ? "End at \(time)" : "End at last \(what) (\(time))", identifier: "endAtLastSet") { finish(discard: discardsUnfinished) },
                                   .init(title: "End now", identifier: "endNow") { finish(discard: discardsUnfinished, endNow: true) },
                                   .init(title: "Cancel", role: .cancel)])
    }
}

extension View {
    /// At least a 44 x 44 pt touch target around a smaller header button.
    fileprivate func headerTarget() -> some View {
        frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    /// A List row with no insets, separators or background (the workout screen draws its own).
    func plainRow(background: Color = .clear) -> some View {
        self.listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(background)
            .buttonStyle(.borderless)
    }
}

/// "Adjust Start/End Time": start is saved now; the end is used when he taps Finish.
private struct AdjustTimesSheet: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let workout: Workout
    @State private var start = Date()
    @State private var setsEnd = false
    @State private var end = Date()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    DatePicker("Start", selection: $start, in: ...Date())
                    Toggle("Set end time", isOn: $setsEnd)
                    if setsEnd { DatePicker("End", selection: $end, in: start...) }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Start/End Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        session.setStart(start)
                        session.plannedEnd = setsEnd ? max(end, start) : nil
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            start = workout.startedAt
            setsEnd = session.plannedEnd != nil
            end = session.plannedEnd ?? Date()
        }
    }
}

/// "Rest Complete!" card: a centred dark card over a dimmed screen, like Strong. Gone after 1.5 s or a tap on the card;
/// taps elsewhere go straight through to the rows underneath.
struct ToastOverlay: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = session.toast {
                // The dim layer lets taps through: checking the next set or tapping + Add Set works straight away.
                Theme.bg.opacity(0.6)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                VStack(spacing: 10) {
                    Image(systemName: "timer")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.tabAccent)
                        .frame(width: 60, height: 60)
                        .background(Theme.accentTint, in: Circle())
                    Text(toast.title)
                        .appFont(20, .bold)
                        .foregroundStyle(Theme.text)
                    if let detail = toast.detail {
                        Text(detail.timesSign)
                            .appFont(15)
                            .foregroundStyle(Theme.textDim)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 22)
                .frame(maxWidth: 300)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
                .padding(.horizontal, 40)
                .onTapGesture { session.dismissToast() }
                // Reference (60 fps): dim in ~50 ms, card in ~120 ms with a slight grow, out in ~100 ms.
                .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                .id(toast.id)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("toast")
            }
        }
        .animation(.easeOut(duration: 0.12), value: session.toast)
    }
}
