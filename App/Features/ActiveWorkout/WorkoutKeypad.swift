import GymCore
import SwiftUI
import UserNotifications

/// Strong's keypad: 4 rows of 44 pt keys 16 pt apart, a 90 pt wide right column of filled keys.
private let panelHeight: CGFloat = 248
private let keyHeight: CGFloat = 44
private let rowSpacing: CGFloat = 16
private let sideKeyWidth: CGFloat = 90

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
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 12)
        .frame(height: panelHeight)
        // Fixed height: the RPE header stops growing before "Back" truncates.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.cardBorder).frame(height: 1) }
        .buttonStyle(.pressable)
    }

    private var digitGrid: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: rowSpacing) {
            GridRow { digit(1); digit(2); digit(3); key(systemImage: "keyboard.chevron.compact.down", label: "Hide keypad", id: "key-hide") { screen.focus = nil } }
            GridRow {
                digit(4); digit(5); digit(6)
                if screen.focus?.kind == .reps {
                    key(text: "RPE", label: "RPE", id: "key-rpe") { screen.showsRPE = true }
                } else {
                    Color.clear.frame(width: sideKeyWidth, height: keyHeight)
                }
            }
            GridRow { digit(7); digit(8); digit(9); stepper }
            GridRow {
                if screen.focus?.kind == .weight {
                    Button { edit { $0.typeDot() } } label: { keyLabel(Locale.current.decimalSeparator ?? ".", size: 28, weight: .semibold) }
                        .accessibilityLabel("Decimal point")
                        .accessibilityIdentifier("key-dot")
                } else { Color.clear.frame(height: keyHeight) }
                digit(0)
                Button { edit { $0.backspace() } } label: {
                    Image(systemName: "delete.left").font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Delete")
                .accessibilityIdentifier("key-back")
                Button { next() } label: {
                    Text(isLastField ? "Done" : "Next")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: sideKeyWidth, height: keyHeight)
                        .background(Theme.tabAccent, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                }
                    .accessibilityIdentifier("key-next")
            }
        }
    }

    private var rpeGrid: some View {
        VStack(spacing: 8) {
            HStack {
                Button { screen.showsRPE = false } label: {
                    Label("Back", systemImage: "chevron.left").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .foregroundStyle(Theme.tabAccent)
                Spacer()
                Text("RPE").font(.headline)
                Spacer()
                Button { setRPE(nil) } label: { Text("Clear").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                    .foregroundStyle(Theme.tabAccent)
                    .accessibilityLabel("Clear RPE")
            }
            .frame(height: 44)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(WorkoutLogic.rpeChoices, id: \.self) { value in
                    Button { setRPE(value) } label: {
                        Text(Fmt.plain(value))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(focusedSet?.rpe == value ? Theme.onAccent : Theme.text)
                            .frame(maxWidth: .infinity, minHeight: keyHeight)
                            .background(focusedSet?.rpe == value ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Theme.field), in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                    }
                    .accessibilityAddTraits(focusedSet?.rpe == value ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var stepper: some View {
        MinusPlusKey(minus: { step(-1) }, plus: { step(1) }, minusLabel: "Decrease", plusLabel: "Increase",
                     minusID: "key-minus", plusID: "key-plus")
    }

    private func digit(_ n: Int) -> some View {
        Button { Haptics.key(); edit { $0.type(digit: n) } } label: { keyLabel("\(n)", size: 26, weight: .medium) }
            .accessibilityIdentifier("key-\(n)")
    }

    /// Size and hit area sit inside the button's label: applied to the button instead, only the glyph took taps.
    private func keyLabel(_ text: String, size: CGFloat, weight: Font.Weight) -> some View {
        Text(text)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight)
            .contentShape(Rectangle())
    }

    private func key(text: String? = nil, systemImage: String? = nil, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let text { Text(text).font(.system(size: 18, weight: .semibold)) }
                else if let systemImage { Image(systemName: systemImage).font(.system(size: 15, weight: .semibold)) }
            }
            .foregroundStyle(Theme.text)
            .frame(width: sideKeyWidth, height: keyHeight)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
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
        Haptics.selection()
        guard let set = focusedSet, let kind = screen.focus?.kind else { return }
        let p = session.placeholder(for: set)
        switch kind {
        case .weight:
            let inc = (screen.editor?.unit ?? .current).step(for: set.workoutExercise?.exercise)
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

    /// Next on a set's reps ticks it and starts its rest, like the check button, when reps were entered (not just last
    /// time's shown in grey, so stepping through fields to adjust later weights ticks nothing); then focus moves on to
    /// the next set's weight as before. A set with no entered reps, or already ticked, is only moved past.
    private func next() {
        if screen.focus?.kind == .reps, let set = focusedSet, !set.isCompleted, (set.reps ?? 0) > 0 {
            Haptics.check()
            session.toggleSetDone(set, haptics: false, saveAfterAnimation: true)
        } else {
            Haptics.next()
        }
        let ids = orderedSets.map(\.id)
        guard let next = screen.focus?.next(in: ids), let set = orderedSets.first(where: { $0.id == next.setID }) else {
            screen.focus = nil
            return
        }
        screen.editor = KeypadEditor(kind: next.kind, weight: set.weight, reps: set.reps, unit: .current)
        screen.focus = next
    }
}

/// Strong's split "-  +" key (the timer panel and the keypad stepper share it).
private struct MinusPlusKey: View {
    let minus: () -> Void
    let plus: () -> Void
    let minusLabel: String
    let plusLabel: String
    let minusID: String
    let plusID: String

    var body: some View {
        HStack(spacing: 0) {
            Button(action: minus) { Image(systemName: "minus").frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()) }
                .accessibilityLabel(minusLabel)
                .accessibilityIdentifier(minusID)
            Rectangle().fill(Theme.card).frame(width: 1)
            Button(action: plus) { Image(systemName: "plus").frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()) }
                .accessibilityLabel(plusLabel)
                .accessibilityIdentifier(plusID)
        }
        .font(.system(size: 20, weight: .regular))
        .foregroundStyle(Theme.text)
        .frame(width: sideKeyWidth, height: keyHeight)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

/// Rest timer controls shown in place of the keypad: big Pause/Resume circle, "- +" (15 s), Reset, Skip. When not
/// resting (opened from the header button) it offers quick durations instead.
struct TimerPanel: View {
    @Environment(\.accentPalette) private var palette
    @Environment(WorkoutSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    let screen: WorkoutScreenState
    /// Notification permission; "Rest alerts are off" shows after a "Don't Allow" (it was never mentioned again).
    @State private var alerts = RestAlertStatus(.notDetermined)

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                if let timer = session.restTimer { pauseCircle(timer) } else { presets }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomLeading) { if alerts.showsOffChip { alertsOffChip } }
            VStack(spacing: rowSpacing) {
                Button {
                    screen.timerPanelRequested = false
                    screen.timerPanelHidden = true
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: sideKeyWidth, height: keyHeight)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                }
                .accessibilityLabel("Hide timer")
                .accessibilityIdentifier("timer-hide")
                if session.restTimer != nil {
                    MinusPlusKey(minus: { session.adjustRest(by: -15) }, plus: { session.adjustRest(by: 15) },
                                 minusLabel: "Minus 15 seconds", plusLabel: "Plus 15 seconds",
                                 minusID: "timer-minus15", plusID: "timer-plus15")
                    Button { session.resetRest() } label: {
                        Text("Reset").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.text)
                            .frame(width: sideKeyWidth, height: keyHeight)
                            .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                    }
                    .accessibilityLabel("Reset rest")
                    .accessibilityIdentifier("timer-reset")
                    Button { session.skipRest() } label: {
                        Text("Skip").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.onAccent)
                            .frame(width: sideKeyWidth, height: keyHeight)
                            .background(Theme.tabAccent, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                    }
                    .accessibilityLabel("Skip rest")
                    .accessibilityIdentifier("timer-skip")
                }
            }
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 12)
        .frame(height: panelHeight)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.cardBorder).frame(height: 1) }
        .buttonStyle(.pressable)
        .task(id: scenePhase) {
            alerts = RestAlertStatus(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
        }
    }

    private var alertsOffChip: some View {
        Button {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
            Label("Rest alerts are off", systemImage: "bell.slash")
                .appFont(13, .semibold)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(Theme.dangerBg, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityHint("Opens Settings to turn on notifications")
        .accessibilityIdentifier("restAlertsOff")
    }


    private func pauseCircle(_ timer: RestTimerState) -> some View {
        Button {
            timer.isPaused ? session.resumeRest() : session.pauseRest()
        } label: {
            // Countdown in big bold digits, the action as a small label under it.
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                VStack(spacing: 4) {
                    Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
                        .numberFont(44)
                        .foregroundStyle(Theme.text)
                        .heroNumber()
                    Overline(timer.isPaused ? "Resume" : "Pause", color: timer.isPaused ? palette.accent : Theme.textDim)
                }
                .padding(.horizontal, 16)
            }
            .frame(width: 164, height: 164)
            .background(Theme.field, in: Circle())
            .overlay { RestRing(timer: timer) }
            .contentShape(Circle())
        }
        .accessibilityLabel(timer.isPaused ? "Resume rest" : "Pause rest")
        .accessibilityIdentifier("timer-pause")
    }

    private var presets: some View {
        VStack(spacing: 10) {
            Text("Start a rest timer").appFont(17, .semibold).frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach([30, 60, 90, 120, 150, 180], id: \.self) { s in
                    Button { session.startManualRest(seconds: s) } label: {
                        Text(Fmt.clock(TimeInterval(s)))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Theme.field, in: Capsule())
                    }
                    .accessibilityHint("Starts a rest")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
    }
}

/// Thin accent ring round the Pause circle showing the rest left (driven by the end date, like the rest bar).
private struct RestRing: View {
    let timer: RestTimerState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Circle()
                .trim(from: 0, to: timer.progress(at: context.date))
                .stroke(Theme.tabAccent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(3)
        }
        .accessibilityHidden(true)
    }
}
