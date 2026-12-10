import GymCore
import SwiftData
import SwiftUI

/// Content of the workout sheet: the active workout, or the summary right after Finish.
struct WorkoutSheet: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Group {
            if let summary = session.presentedSummary {
                FinishSummaryView(summary: summary)
            } else if let workout = session.activeWorkout {
                ActiveWorkoutView(workout: workout)
            } else {
                Theme.bg
            }
        }
        .overlay(alignment: .top) { ToastOverlay(topPadding: 60) }
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bg)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

/// UI state of the active workout screen shared by the rows, keypad and timer panel.
@MainActor @Observable
final class WorkoutScreenState {
    /// The focused number pill (custom keypad is up), nil = none.
    var focus: SetField?
    var editor: KeypadEditor?
    var showsRPE = false
    /// Timer panel opened with the header button.
    var timerPanelRequested = false
    /// Timer panel hidden by the user during the current rest.
    var timerPanelHidden = false
}

struct ActiveWorkoutView: View {
    @Environment(WorkoutSession.self) private var session
    let workout: Workout
    @State private var screen = WorkoutScreenState()

    @State private var askFinish = false
    @State private var askCancel = false
    @State private var renaming = false
    @State private var nameDraft = ""
    @State private var adjustingTimes = false
    @State private var editingNote = false
    @State private var addingExercises = false
    @FocusState private var noteFocused: Bool

    private var timerPanelVisible: Bool {
        screen.timerPanelRequested || (session.restTimer != nil && !screen.timerPanelHidden)
    }

    private var hasUnfinishedSets: Bool { workout.entries.contains { $0.sets.contains { !$0.isCompleted } } }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                List {
                    titleSection
                    ForEach(Array(workout.sortedEntries.enumerated()), id: \.element.id) { index, entry in
                        ExerciseSection(entry: entry, index: index, screen: screen)
                    }
                    footer
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 0)
                .onChange(of: screen.focus) { _, focus in
                    guard let focus else { return }
                    withAnimation { proxy.scrollTo(focus.setID) }
                }
            }
            bottomPanel
        }
        .background(Theme.bg)
        #if DEBUG
        .onAppear {
            guard WorkoutDebug.screen == "editing", let set = workout.sortedEntries.first?.sortedSets.dropFirst().first else { return }
            screen.editor = KeypadEditor(kind: .reps, weight: set.weight, reps: set.reps)
            screen.focus = SetField(setID: set.id, kind: .reps)
        }
        #endif
        .onChange(of: session.restTimer?.startedAt){ _, _ in
            screen.timerPanelHidden = false
            screen.timerPanelRequested = false
        }
        .onChange(of: noteFocused) { _, focused in if focused { screen.focus = nil } }
        .confirmationDialog("Finish workout?", isPresented: $askFinish, titleVisibility: .visible) {
            Button("Complete Unfinished Sets") { finish(discard: false) }
            Button("Discard Unfinished Sets", role: .destructive) { finish(discard: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Unfinished sets will be discarded unless you complete them.")
        }
        .confirmationDialog("Discard this workout?", isPresented: $askCancel, titleVisibility: .visible) {
            Button("Discard Workout", role: .destructive) { session.cancel() }
            Button("Keep Going", role: .cancel) {}
        }
        .alert("Workout name", isPresented: $renaming) {
            TextField("Name", text: $nameDraft)
            Button("Save") { session.rename(nameDraft) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $adjustingTimes) { AdjustTimesSheet(workout: workout) }
        .sheet(isPresented: $addingExercises) {
            ExercisePickerView(title: "Add Exercises", multiple: true) { picked in
                for exercise in picked { session.addExercise(exercise) }
            }
        }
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
                if let timer = session.restTimer {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Label(Fmt.clock(timer.remaining(at: context.date).rounded(.up)), systemImage: "timer")
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                    }
                } else {
                    Image(systemName: "timer")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 40, height: 32)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(minHeight: 44)
            .accessibilityLabel("Rest timer")
            .accessibilityIdentifier("timerButton")
            Spacer()
            Button("Finish") {
                screen.focus = nil
                if hasUnfinishedSets { askFinish = true } else { finish(discard: false) }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16).frame(height: 32)
            .background(Theme.good, in: RoundedRectangle(cornerRadius: 8))
            .frame(minHeight: 44)
            .accessibilityIdentifier("finishButton")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    // MARK: Title

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(workout.name).font(.system(size: 22, weight: .bold)).lineLimit(2)
                Menu {
                    Button("Edit Workout Name", systemImage: "pencil") { nameDraft = workout.name; renaming = true }
                    Button("Adjust Start/End Time", systemImage: "clock.arrow.circlepath") { adjustingTimes = true }
                    Button(workout.notes.isEmpty ? "Add Note" : "Edit Note", systemImage: "note.text") {
                        editingNote = true
                        noteFocused = true
                    }
                } label: { ChipLabel() }
                .accessibilityLabel("Workout options")
            }
            Label(workout.startedAt.formatted(.dateTime.month(.abbreviated).day().year()), systemImage: "calendar")
                .labelStyle(CompactLabelStyle())
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(Fmt.clock(max(0, (session.plannedEnd ?? context.date).timeIntervalSince(workout.startedAt))), systemImage: "clock")
                    .labelStyle(CompactLabelStyle()).monospacedDigit()
            }
            if editingNote || !workout.notes.isEmpty {
                TextField("Workout note", text: Binding(get: { workout.notes }, set: { session.setNotes($0) }), axis: .vertical)
                    .focused($noteFocused)
                    .font(.system(size: 15))
                    .padding(8)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
                    .onSubmit { editingNote = false }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .plainRow()
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 14) {
            Button("Add Exercises") { screen.focus = nil; addingExercises = true }
                .buttonStyle(.primary(.tint))
                .accessibilityIdentifier("addExercises")
            Button("Cancel Workout") { screen.focus = nil; askCancel = true }
                .buttonStyle(.primary(.danger))
                .accessibilityIdentifier("cancelWorkout")
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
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

    private func finish(discard: Bool) {
        screen.focus = nil
        session.finish(discardUnfinished: discard)
    }
}

extension View {
    /// A List row with no insets, separators or background (the workout screen draws its own).
    func plainRow(background: Color = .clear) -> some View {
        self.listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(background)
            .buttonStyle(.borderless)
    }
}

/// Small dim icon + text, tight spacing (date and elapsed time under the workout title).
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 13)).frame(width: 16)
            configuration.title.font(.system(size: 14))
        }
        .foregroundStyle(Theme.textDim)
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
                DatePicker("Start", selection: $start, in: ...Date())
                Toggle("Set end time", isOn: $setsEnd)
                if setsEnd { DatePicker("End", selection: $end, in: start...) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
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

/// "Rest complete. Next: ..." banner.
struct ToastOverlay: View {
    @Environment(WorkoutSession.self) private var session
    /// Below the workout header inside the sheet, so Finish and the timer button stay visible.
    var topPadding: CGFloat = 8

    var body: some View {
        if let toast = session.toast {
            Text(toast.text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Theme.good.opacity(0.95), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .padding(.top, topPadding)
                .onTapGesture { session.dismissToast() }
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(toast.id)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("toast")
        }
    }
}
