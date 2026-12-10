import GymCore
import SwiftUI

private let panelHeight: CGFloat = 250

/// Custom numeric keypad (replaces the system keyboard) for the focused lbs/Reps pill.
struct WorkoutKeypad: View {
    @Environment(WorkoutSession.self) private var session
    let workout: Workout
    let screen: WorkoutScreenState

    private var orderedSets: [SetEntry] { workout.sortedEntries.flatMap(\.sortedSets) }
    private var focusedSet: SetEntry? { orderedSets.first { $0.id == screen.focus?.setID } }
    private var isLastField: Bool { screen.focus?.next(in: orderedSets.map(\.id)) == nil }

    var body: some View {
        Group {
            if screen.showsRPE { rpeGrid } else { digitGrid }
        }
        .padding(10)
        .frame(height: panelHeight)
        .background(Theme.field)
    }

    private var digitGrid: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow { digit(1); digit(2); digit(3); key(systemImage: "keyboard.chevron.compact.down", label: "Hide keypad", id: "key-hide") { screen.focus = nil } }
            GridRow {
                digit(4); digit(5); digit(6)
                if screen.focus?.kind == .reps {
                    key(text: "RPE", label: "RPE", id: "key-rpe") { screen.showsRPE = true }
                } else {
                    Color.clear
                }
            }
            GridRow { digit(7); digit(8); digit(9); stepper }
            GridRow {
                if screen.focus?.kind == .weight { key(text: ".", label: "Decimal point", id: "key-dot") { edit { $0.typeDot() } } } else { Color.clear }
                digit(0)
                key(systemImage: "delete.left", label: "Delete", id: "key-back") { edit { $0.backspace() } }
                Button(isLastField ? "Done" : "Next") { next() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("key-next")
            }
        }
    }

    private var rpeGrid: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Back", systemImage: "chevron.left") { screen.showsRPE = false }
                Spacer()
                Text("RPE").font(.headline)
                Spacer()
                Button("Clear") { setRPE(nil) }
            }
            .frame(height: 36)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(WorkoutLogic.rpeChoices, id: \.self) { value in
                    Button(Fmt.plain(value)) { setRPE(value) }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(focusedSet?.rpe == value ? .white : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(focusedSet?.rpe == value ? Theme.accent : Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var stepper: some View {
        HStack(spacing: 0) {
            Button { step(-1) } label: { Image(systemName: "minus").frame(maxWidth: .infinity, maxHeight: .infinity) }
                .accessibilityLabel("Decrease")
                .accessibilityIdentifier("key-minus")
            Button { step(1) } label: { Image(systemName: "plus").frame(maxWidth: .infinity, maxHeight: .infinity) }
                .accessibilityLabel("Increase")
                .accessibilityIdentifier("key-plus")
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(Theme.text)
        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
    }

    private func digit(_ n: Int) -> some View {
        Button("\(n)") { edit { $0.type(digit: n) } }
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .accessibilityIdentifier("key-\(n)")
    }

    private func key(text: String? = nil, systemImage: String? = nil, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let text { Text(text) } else if let systemImage { Image(systemName: systemImage) }
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: Actions

    /// Applies a key to the editor and writes the value through to the set.
    private func edit(_ change: (inout KeypadEditor) -> Void) {
        guard var editor = screen.editor, let set = focusedSet else { return }
        change(&editor)
        screen.editor = editor
        switch editor.kind {
        case .weight: session.setWeight(editor.weight, for: set)
        case .reps: session.setReps(editor.reps, for: set)
        }
    }

    private func step(_ direction: Double) {
        guard let set = focusedSet, let kind = screen.focus?.kind else { return }
        let p = session.placeholder(for: set)
        switch kind {
        case .weight:
            let inc = set.workoutExercise?.exercise?.effectiveWeightIncrement ?? 5
            edit { $0.step(by: direction * inc, fallback: p.weight) }
        case .reps:
            edit { $0.step(by: direction, fallback: p.reps.map(Double.init)) }
        }
    }

    private func setRPE(_ value: Double?) {
        guard let set = focusedSet else { return }
        session.setRPE(value, for: set)
        screen.showsRPE = false
    }

    private func next() {
        let ids = orderedSets.map(\.id)
        guard let next = screen.focus?.next(in: ids), let set = orderedSets.first(where: { $0.id == next.setID }) else {
            screen.focus = nil
            return
        }
        screen.editor = KeypadEditor(kind: next.kind, weight: set.weight, reps: set.reps)
        screen.focus = next
    }
}

/// Rest timer controls shown in place of the keypad: big Pause/Resume, -/+ 15 s, Reset, Skip. When not resting
/// (opened from the header button) it offers quick durations instead.
struct TimerPanel: View {
    @Environment(WorkoutSession.self) private var session
    let screen: WorkoutScreenState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    screen.timerPanelRequested = false
                    screen.timerPanelHidden = true
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 64, height: 36)
                        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Hide timer")
                .accessibilityIdentifier("timer-hide")
            }
            if let timer = session.restTimer { controls(timer) } else { presets }
        }
        .padding(10)
        .frame(height: panelHeight)
        .background(Theme.field)
    }

    private func controls(_ timer: RestTimerState) -> some View {
        HStack(spacing: 16) {
            Button {
                timer.isPaused ? session.resumeRest() : session.pauseRest()
            } label: {
                VStack(spacing: 4) {
                    Text(timer.isPaused ? "Resume" : "Pause").font(.system(size: 20, weight: .semibold))
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
                            .font(.system(size: 15)).monospacedDigit().foregroundStyle(Theme.textDim)
                    }
                }
                .foregroundStyle(Theme.text)
                .frame(width: 150, height: 150)
                .background(Theme.bg, in: Circle())
            }
            .accessibilityIdentifier("timer-pause")
            .frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    Button { session.adjustRest(by: -15) } label: {
                        Text("-15").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .accessibilityLabel("Minus 15 seconds")
                    .accessibilityIdentifier("timer-minus15")
                    Button { session.adjustRest(by: 15) } label: {
                        Text("+15").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .accessibilityLabel("Plus 15 seconds")
                    .accessibilityIdentifier("timer-plus15")
                }
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                Button { session.resetRest() } label: {
                    Text("Reset").frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityIdentifier("timer-reset")
                Button { session.skipRest() } label: {
                    Text("Skip").foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityIdentifier("timer-skip")
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(width: 130)
        }
        .padding(.top, 4)
    }

    private var presets: some View {
        VStack(spacing: 10) {
            Text("Start a rest timer").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach([30, 60, 90, 120, 150, 180], id: \.self) { s in
                    Button(Fmt.clock(TimeInterval(s))) { session.startManualRest(seconds: s) }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Spacer(minLength: 0)
        }
    }
}
