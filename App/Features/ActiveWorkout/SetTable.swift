import GymCore
import SwiftData
import SwiftUI

/// Column widths of the set table (header and rows share them).
enum SetColumns {
    static let set: CGFloat = 32
    static let pill: CGFloat = 72
    static let check: CGFloat = 36
    static let spacing: CGFloat = 6
    /// Leading/trailing inset of the table inside the exercise card.
    static let inset: CGFloat = 12
    /// Gap between the screen edge and the exercise card, and between cards.
    static let cardMargin: CGFloat = 12
}

/// Which part of an exercise card a List row is: each exercise is several rows (so sets keep swipe-to-delete), drawn
/// as one rounded card by giving the first and last rows the rounded corners.
enum CardPart { case top, middle, bottom }

extension View {
    /// A row of an exercise card in the active workout: card fill, inset from the screen edges, no separators.
    func workoutCardRow(_ part: CardPart) -> some View {
        let gap = part == .top ? SetColumns.cardMargin : 0
        return self
            .padding(.top, gap)
            .listRowInsets(EdgeInsets(top: 0, leading: SetColumns.cardMargin, bottom: 0, trailing: SetColumns.cardMargin))
            .listRowSeparator(.hidden)
            .listRowBackground(WorkoutCardPiece(part: part).padding(.horizontal, SetColumns.cardMargin).padding(.top, gap))
            .buttonStyle(.borderless)
    }
}

/// One row's share of an exercise card, with the same depth as `cardStyle` split over the rows (a row can't know the
/// card's height): the top row lightens from the card colour to `cardTop` with the lit edge, the bottom row darkens
/// to `cardBottom`, middle rows are the plain card with faint side edges.
private struct WorkoutCardPiece: View {
    let part: CardPart

    var body: some View {
        let r = Theme.cornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: part == .top ? r : 0, bottomLeadingRadius: part == .bottom ? r : 0,
                                           bottomTrailingRadius: part == .bottom ? r : 0, topTrailingRadius: part == .top ? r : 0,
                                           style: .continuous)
        let (fill, edge): ([Color], [Color]) = switch part {
        case .top: ([Theme.cardTop, Theme.card], [.white.opacity(0.09), .white.opacity(0.04)])
        case .middle: ([Theme.card, Theme.card], [.white.opacity(0.04), .white.opacity(0.03)])
        case .bottom: ([Theme.card, Theme.cardBottom], [.white.opacity(0.03), .white.opacity(0.02)])
        }
        shape.fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
            .overlay {
                // Middle rows: only the side edges (a full outline would draw lines between rows).
                if part == .middle {
                    HStack {
                        Rectangle().fill(edge[0]).frame(width: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(edge[0]).frame(width: 1)
                    }
                } else {
                    shape.strokeBorder(LinearGradient(colors: edge, startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        .mask(alignment: part == .top ? .top : .bottom) {
                            // Drop the stroke's seam along the edge that joins the next row.
                            Rectangle().padding(part == .top ? .bottom : .top, 1)
                        }
                }
            }
    }
}

enum FocusMetric: String, CaseIterable {
    case totalVolume, volumeIncrease, totalReps, weightPerRep
    var title: String {
        switch self {
        case .totalVolume: "Total volume"
        case .volumeIncrease: "Change from last time"
        case .totalReps: "Total reps"
        case .weightPerRep: "Average weight per rep"
        }
    }
}

/// One exercise of the active workout: header, column titles, set rows with rest lines, "+ Add Set".
struct ExerciseSection: View {
    @Environment(WorkoutSession.self) private var session
    let entry: WorkoutExercise
    /// Position in the workout (accessibility identifiers "check-<exercise>-<set>").
    let index: Int
    let screen: WorkoutScreenState

    @AppStorage("focusMetric") private var focusMetricRaw = ""
    @State private var editingNote = false
    @State private var replacing = false
    @State private var settingRestForAll = false
    @State private var askRemove = false
    @State private var restTarget: SetEntry?
    @State private var showsDetail = false
    @State private var showsHowTo = false
    @State private var showsPlates = false
    @State private var editingSettings = false
    @State private var settingsDraft = ""
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sets = entry.sortedSets
        let placeholders = session.placeholders(for: entry)
        let previous = entry.exercise.map { session.previousSets(for: $0, in: entry.workout) } ?? []
        Group {
            exerciseHeader(sets: sets, placeholders: placeholders, previous: previous)
                .sheet(isPresented: $showsDetail) {
                    if let exercise = entry.exercise { ExerciseDetailSheet(exercise: exercise) }
                }
                .sheet(isPresented: $showsHowTo) {
                    if let exercise = entry.exercise { ExerciseAboutSheet(exercise: exercise) }
                }
                .alert("Machine settings", isPresented: $editingSettings) {
                    TextField("e.g. Seat 4, pin 7", text: $settingsDraft)
                    Button("Save") {
                        let text = settingsDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        entry.exercise?.pinnedNote = text.isEmpty ? nil : text
                        context.saveOrReport()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Shown under the exercise name every time you do it.")
                }
                .sheet(isPresented: $showsPlates) {
                    // The next set to do (typed weight, else its placeholder).
                    let next = sets.firstIndex { !$0.isCompleted } ?? 0
                    PlateCalculatorSheet(pounds: sets.indices.contains(next)
                        ? sets[next].weight ?? (next < placeholders.count ? placeholders[next].weight : nil) : nil)
                }
                .sheet(isPresented: $replacing) {
                    ExercisePickerView(title: "Replace Exercise", multiple: false) { picked in
                        if let first = picked.first { session.replaceExercise(entry, with: first) }
                    }
                }
                .sheet(item: $restTarget) { set in
                    RestPickerSheet(title: "Rest after set", seconds: set.restSeconds) { session.setRest($0, for: set) }
                }
                .sheet(isPresented: $settingRestForAll) {
                    RestPickerSheet(title: "Rest for all sets", seconds: sets.first?.restSeconds ?? session.settings.defaultRest) {
                        session.setRestForAll(entry, seconds: $0)
                    }
                }
                .confirmationDialog("Remove \(entry.exercise?.name ?? "exercise")?", isPresented: $askRemove,
                                    titleVisibility: .visible) {
                    Button("Remove Exercise", role: .destructive) {
                        screen.focus = nil
                        Motion.perform(reduceMotion) { session.removeExercise(entry) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            // The set table is a fixed grid of pills and rest lines: its text grows up to xLarge, then stays (at
            // accessibility sizes it would overlap the rest lines); names, notes and buttons around it keep scaling.
            columnHeader
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                SetRow(set: set, number: sets[..<index].filter { $0.type != .warmup }.count + 1,
                       placeholder: index < placeholders.count ? placeholders[index] : (nil, nil),
                       previous: index < previous.count ? previous[index] : nil,
                       screen: screen, editRest: { restTarget = set }, idSuffix: "\(self.index)-\(index)")
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .id(set.id)
                    .workoutCardRow(.middle)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete", role: .destructive) {
                            if screen.focus?.setID == set.id { screen.focus = nil }
                            Motion.perform(reduceMotion) { session.deleteSet(set) }
                        }
                    }
            }
            Button {
                screen.focus = nil
                // The new row slides in under the last one instead of appearing at once.
                Motion.perform(reduceMotion) { _ = session.addSet(to: entry) }
            } label: {
                (Text("+ Add Set").foregroundStyle(Theme.text)
                 + Text("  ·  \(Fmt.clock(TimeInterval(sets.last?.restSeconds ?? session.settings.defaultRest)))").foregroundStyle(Theme.textDim))
                    .appFont(15, .semibold, mono: true)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Theme.field, in: Capsule())
                    // Visually 36 pt; the tap area stays 44 pt.
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("addSet-\(index)")
            .padding(.horizontal, SetColumns.inset)
            .padding(.top, 2)
            .padding(.bottom, 6)
            .workoutCardRow(.bottom)
        }
    }

    private func exerciseHeader(sets: [SetEntry], placeholders: [(weight: Double?, reps: Int?)], previous: [SetEntry]) -> some View {
        let values = metricValues(sets: sets, placeholders: placeholders, previous: previous)
        let metric = FocusMetric(rawValue: focusMetricRaw)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Button { showsDetail = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(entry.exercise?.name ?? "Exercise")
                                .appFont(17, .semibold)
                                .foregroundStyle(Theme.text)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textDim)
                                .accessibilityHidden(true)
                        }
                        // A 44 pt target round a ~20 pt line of text; the padding gives the extra height back.
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .padding(.vertical, -12)
                    .disabled(entry.exercise == nil)
                    .accessibilityHint("Shows the exercise history, charts and records")
                    if let pinned = entry.exercise?.pinnedNote, !pinned.isEmpty {
                        Text(pinned)
                            .appFont(13).foregroundStyle(Theme.textDim)
                            .accessibilityLabel("Machine settings: \(pinned)")
                            .accessibilityIdentifier("pinnedNote-\(index)")
                    }
                    if let metric {
                        Text("\(metric.title): \(values[metric] ?? "-")")
                            .appFont(13, mono: true).foregroundStyle(Theme.textDim)
                    }
                }
                Spacer()
                Menu {
                    Button(entry.notes.isEmpty ? "Add Note" : "Edit Note", systemImage: "note.text") { Motion.perform(reduceMotion) { editingNote = true } }
                    // Was an unlabelled chain icon beside the menu ("focus metric"); as a named choice here it says
                    // what it does. One line under every exercise's name, with today's value next to each choice.
                    Picker(selection: $focusMetricRaw) {
                        Text("Nothing").tag("")
                        ForEach(FocusMetric.allCases, id: \.self) { metric in
                            Text("\(metric.title): \(values[metric] ?? "-")").tag(metric.rawValue)
                        }
                    } label: {
                        Label("Show under name", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .pickerStyle(.menu)
                    if entry.exercise != nil {
                        Button("How To", systemImage: "questionmark.circle") { screen.focus = nil; showsHowTo = true }
                        Button("Watch Video", systemImage: "play.rectangle") { if let e = entry.exercise { ExerciseVideoLinks.watch(e) } }
                        Button("Machine Settings", systemImage: "slider.horizontal.3") {
                            settingsDraft = entry.exercise?.pinnedNote ?? ""
                            editingSettings = true
                        }
                    }
                    if entry.exercise?.category == .barbell {
                        Button("Plate Calculator", systemImage: "circle.grid.2x1") { screen.focus = nil; showsPlates = true }
                    }
                    Button("Replace Exercise", systemImage: "arrow.triangle.2.circlepath") { replacing = true }
                    Button("Set Rest Timer for All Sets", systemImage: "timer") { settingRestForAll = true }
                    Button("Remove Exercise", systemImage: "xmark", role: .destructive) { askRemove = true }
                } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("Exercise options")
            }
            if editingNote || !entry.notes.isEmpty {
                TextField("Exercise note", text: Binding(get: { entry.notes }, set: { session.setNotes($0, for: entry) }), axis: .vertical)
                    .appFont(15)
                    .insetField(padding: 8)
                    .onSubmit { editingNote = false }
            }
        }
        .padding(.leading, SetColumns.inset).padding(.trailing, SetColumns.inset - 5)
        .padding(.top, 6)
        .workoutCardRow(.top)
    }

    private var columnHeader: some View {
        HStack(spacing: SetColumns.spacing) {
            Overline("Set").frame(width: SetColumns.set)
            Overline("Previous").frame(maxWidth: .infinity)
            Overline(WeightUnit.current == .lb ? "lbs" : "kg").frame(width: SetColumns.pill)
            Overline("Reps").frame(width: SetColumns.pill)
            Image(systemName: "checkmark").appFont(11, .bold).foregroundStyle(Theme.textDim).frame(width: SetColumns.check)
        }
        .padding(.horizontal, SetColumns.inset)
        .frame(minHeight: 30)
        .workoutCardRow(.middle)
    }

    /// Strong-style focus metrics, counting typed values or placeholders of every non-warm-up set.
    private func metricValues(sets: [SetEntry], placeholders: [(weight: Double?, reps: Int?)], previous: [SetEntry]) -> [FocusMetric: String] {
        var volume = 0.0, reps = 0
        for (i, s) in sets.enumerated() where s.type != .warmup {
            let w = s.weight ?? (i < placeholders.count ? placeholders[i].weight : nil) ?? 0
            let r = s.reps ?? (i < placeholders.count ? placeholders[i].reps : nil) ?? 0
            volume += w * Double(r)
            reps += r
        }
        let last = Stats.volume(previous)
        let increase = last > 0 ? (volume - last) / last * 100 : 0
        return [
            .totalVolume: Fmt.mass(volume),
            .volumeIncrease: "\(Fmt.weight(increase.rounded()))%",
            .totalReps: "\(reps) reps",
            .weightPerRep: reps > 0 ? Fmt.mass(volume / Double(reps), whole: true) : "-",
        ]
    }
}

/// The Exercises tab's detail screen in a sheet over the workout.
private struct ExerciseDetailSheet: View {
    let exercise: Exercise
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ExerciseDetailView(exercise: exercise)
                .toolbar { SheetCloseItem(placement: .topBarLeading) { dismiss() } }
        }
        .presentationBackground(Theme.bg)
    }
}

/// One set row plus the rest line (or running rest bar) under it.
struct SetRow: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let set: SetEntry
    /// Working-set number (warm-ups show "W" and are not counted).
    let number: Int
    let placeholder: (weight: Double?, reps: Int?)
    let previous: SetEntry?
    let screen: WorkoutScreenState
    let editRest: () -> Void
    /// "<exercise index>-<set index>" for accessibility identifiers.
    var idSuffix = ""
    /// Bumped on every tick (not un-tick): runs the row pulse once.
    @State private var tickPulse = 0
    /// The check button already started the pulse in the tap's own update (so `onChange` does not start it again).
    @State private var pulsedByTap = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: SetColumns.spacing) {
                typeMenu
                Button {
                    if let previous { session.copy(previous, into: set) }
                } label: {
                    Text(previous.map { Fmt.set(weight: $0.weight, reps: $0.reps).timesSign } ?? "-")
                        .appFont(16)
                        // Strong brightens "Previous" on the row being edited.
                        .foregroundStyle(screen.focus?.setID == set.id ? Theme.text : set.isCompleted ? Theme.doneFaint : Theme.textFaint)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(previous == nil)
                .accessibilityLabel(previous == nil ? "No previous set" : "Copy previous set")
                .accessibilityValue(previous.map { Fmt.set(weight: $0.weight, reps: $0.reps) } ?? "")
                pill(.weight, text: set.weight.map { Fmt.plain(WeightUnit.current.display($0)) },
                     placeholder: placeholder.weight.map { Fmt.plain(WeightUnit.current.display($0)) })
                pill(.reps, text: set.reps.map(String.init), placeholder: placeholder.reps.map(String.init), rpe: set.rpe)
                checkButton
            }
            .padding(.horizontal, SetColumns.inset)
            .frame(height: 44)
            // The pills and number badge lose their boxes in the tap's own frame, like the reference: no fade, whatever
            // transaction the tick runs in. The check fills at once too (the reference is fully green within ~33 ms; any
            // animation here started 50-90 ms late in the simulator, see HANDOFF pass 10).
            .animation(nil, value: set.isCompleted)
            // Tick pulse, measured on the reference at 60 fps (pass 10): the row's contents grow to ~1.044 in ~50 ms,
            // hold for ~90 ms and are back by ~260 ms. Only the contents scale; the green fill stays inside the card.
            .keyframeAnimator(initialValue: 1.0, trigger: tickPulse) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(1.044, duration: 0.05)
                LinearKeyframe(1.044, duration: 0.09)
                CubicKeyframe(1.0, duration: 0.12)
            }
            .background(tint)
            // The green fill: same frame as the tap.
            .animation(nil, value: set.isCompleted)
            restLine
        }
        // Ticks from elsewhere (watch, lock screen) pulse too.
        .onChange(of: set.isCompleted) { old, new in
            if pulsedByTap { pulsedByTap = false; return }
            if new, !old, !reduceMotion { tickPulse += 1 }
        }
    }

    /// Completed rows (and their rest line) are tinted; the running rest bar sits on the plain background like Strong.
    private var tint: Color { self.set.isCompleted ? Theme.goodRow : .clear }

    private var typeMenu: some View {
        Menu {
            Picker("Set type", selection: Binding(get: { set.type }, set: { session.setType($0, for: set) })) {
                Text("Normal").tag(SetType.normal)
                Text("Warm-up (W)").tag(SetType.warmup)
                Text("Drop Set (D)").tag(SetType.drop)
                Text("Failure (F)").tag(SetType.failure)
            }
            Button("Delete Set", systemImage: "trash", role: .destructive) {
                if screen.focus?.setID == set.id { screen.focus = nil }
                Motion.perform(reduceMotion) { session.deleteSet(set) }
            }
        } label: {
            Text(set.type.letter ?? "\(number)")
                .appFont(17, .semibold)
                .foregroundStyle(typeColor)
                .frame(width: SetColumns.set, height: 30)
                .background(set.isCompleted ? .clear : Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // 44 pt wide target in a 32 pt column: the extra 6 pt a side is the empty gap next to it.
        .padding(.horizontal, (SetColumns.set - 44) / 2)
        .accessibilityLabel(set.type == .warmup ? "Set type: warm-up" : "Set \(number) type: \(typeName)")
        .accessibilityValue(set.type.letter ?? "\(number)")
        .accessibilityIdentifier("setType-\(idSuffix)")
    }

    private var typeName: String {
        switch set.type {
        case .normal: "normal"
        case .warmup: "warm-up"
        case .drop: "drop set"
        case .failure: "failure"
        }
    }

    private var typeColor: Color {
        switch set.type {
        case .normal: Theme.text
        case .warmup: Theme.warmup
        case .drop: set.isCompleted ? Theme.doneDrop : Theme.drop
        case .failure: set.isCompleted ? Theme.doneFailure : Theme.failure
        }
    }

    private func pill(_ kind: SetFieldKind, text: String?, placeholder: String?, rpe: Double? = nil) -> some View {
        let field = SetField(setID: set.id, kind: kind)
        let focused = screen.focus == field
        let shown: String? = focused ? (screen.editor?.text).flatMap { $0.isEmpty ? nil : $0 } : text
        return Button {
            screen.showsRPE = false
            screen.editor = KeypadEditor(kind: kind, weight: set.weight, reps: set.reps, unit: .current)
            screen.focus = field
        } label: {
            ZStack(alignment: .topTrailing) {
                Text(Fmt.localDecimal(shown ?? placeholder ?? ""))
                    .appFont(17, .semibold)
                    .monospacedDigit()
                    // Strong shows template/previous values in white too: a pre-filled set looks ready to check.
                    .foregroundStyle(Theme.text)
                    .frame(width: SetColumns.pill, height: 30)
                if let rpe {
                    Text("@\(Fmt.plain(rpe))").appFont(9, .bold).foregroundStyle(set.isCompleted ? Theme.doneAccent : Theme.tabAccent).padding(2)
                }
            }
            .background(set.isCompleted && !focused ? .clear : Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            // The reference's focus ring fades out over ~150 ms when the set is ticked.
            // (the field stays focused until the rest takes over a moment later, but its ring goes with the tick).
            .overlay(RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous)
                .stroke(focused && !set.isCompleted ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Color.clear), lineWidth: 2)
                .animation(reduceMotion ? nil : Motion.fade, value: focused && !set.isCompleted))
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(kind == .weight ? "Weight" : "Reps")
        .accessibilityIdentifier("\(kind == .weight ? "weight" : "reps")-\(idSuffix)")
        .accessibilityValue(shown ?? placeholder ?? "empty")
    }

    private var checkButton: some View {
        Button {
            // Haptic first, before any model change, save or animation (pass 10; it used to play inside
            // `toggleSetDone`, after the placeholder lookup and rest bookkeeping).
            if set.isCompleted {
                Haptics.uncheck()
                if screen.focus?.setID == set.id { screen.focus = nil }
                Motion.perform(reduceMotion) { session.toggleSetDone(set, haptics: false, saveAfterAnimation: true) }
                return
            }
            Haptics.check()
            if !reduceMotion { tickPulse += 1; pulsedByTap = true }
            // Two steps, as measured on the reference at 60 fps: the row turns done in this frame (fill, check,
            // pulse) with nothing else moving; `Motion.restDelay` later the keypad gives way to the timer panel and the rest
            // line grows into the tall bar (~100 ms), pushing the rows below down. Doing it all in one update also
            // put the timer panel's first layout into the tick's first frames.
            let tickedAt = Date()
            session.toggleSetDone(set, now: tickedAt, haptics: false, saveAfterAnimation: true, startsRest: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.restDelay) {
                guard !set.isDeleted, set.isCompleted else { return }
                withAnimation(Motion.restIn(reduceMotion)) {
                    if screen.focus != nil { screen.focusClearedByTick = true }
                    screen.focus = nil
                    session.startRest(after: set, now: tickedAt)
                }
            }
        } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(set.isCompleted ? Theme.onGood : Theme.textDim)
                .frame(width: SetColumns.check, height: 30)
                .background(set.isCompleted ? Theme.good : Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // 44 pt wide target in a 36 pt column, over the empty gaps beside it.
        .padding(.horizontal, (SetColumns.check - 44) / 2)
        // No pressed dimming: the system highlight faded the new green in over ~100 ms after the tap.
        .buttonStyle(InstantButtonStyle())
        .accessibilityLabel(set.isCompleted ? "Uncheck set" : "Complete set")
        .accessibilityValue(set.type == .warmup ? "Warm-up" : "Set \(number)")
        .accessibilityIdentifier("check-\(idSuffix)")
    }

    @ViewBuilder private var restLine: some View {
        if let timer = session.restTimer, timer.setID == set.id {
            RestBar(timer: timer)
                .padding(.horizontal, SetColumns.inset)
                .padding(.vertical, 4)
                .transition(reduceMotion ? .opacity : .growY)
                .onTapGesture { screen.focus = nil; screen.timerPanelHidden = false }
        } else if set.restSeconds > 0 {
            Button(action: editRest) {
                HStack(spacing: 10) {
                    line
                    Text(Fmt.clock(TimeInterval(set.restSeconds)))
                        .appFont(13, .semibold, mono: true)
                        .foregroundStyle(set.isCompleted ? Theme.good : Theme.textDim)
                        .fixedSize()
                    line
                }
                .foregroundStyle(set.isCompleted ? Theme.goodLine : Theme.cardBorder)
                .padding(.horizontal, SetColumns.inset)
                .frame(height: 20)
                .contentShape(Rectangle())
                .background(tint)
                .animation(nil, value: set.isCompleted)
            }
            .accessibilityLabel("Rest \(Fmt.clock(TimeInterval(set.restSeconds))), edit")
            .accessibilityIdentifier("rest-\(idSuffix)")
        } else {
            Button(action: editRest) {
                Text("Rest off").appFont(12).foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, minHeight: 20)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Rest off, edit")
            .accessibilityIdentifier("rest-\(idSuffix)")
        }
    }

    private var line: some View { Capsule().frame(height: 1) }
}

/// A button with no pressed look at all (the check: its own change of colour is the feedback).
private struct InstantButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// The running rest: tall accent bar emptying toward the left with the live countdown, driven by the end date.
struct RestBar: View {
    let timer: RestTimerState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let progress = timer.progress(at: context.date)
            let label = Text(Fmt.clock(timer.remaining(at: context.date).rounded(.up)) + (timer.isPaused ? "  Paused" : ""))
                .appFont(17, .semibold, mono: true)
            // Like Strong the countdown is white over the filled part and accent over the empty track.
            GeometryReader { geo in
                let fill = geo.size.width * progress
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.accentTrack)
                    label.foregroundStyle(Theme.tabAccent).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(Theme.tabAccent).frame(width: fill)
                    label.foregroundStyle(Theme.onAccent).frame(width: geo.size.width, height: geo.size.height)
                        .mask(alignment: .leading) { Rectangle().frame(width: fill) }
                }
            }
            .frame(height: 34)
            .clipShape(RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rest remaining")
            .accessibilityValue(Fmt.clock(timer.remaining(at: context.date).rounded(.up)))
            .accessibilityIdentifier("restBar")
        }
    }
}

/// Wheel picker for a rest duration (5 s steps, or off).
struct RestPickerSheet: View {
    let title: String
    @State var seconds: Int
    let onSave: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    init(title: String, seconds: Int, onSave: @escaping (Int) -> Void) {
        self.title = title
        _seconds = State(initialValue: WorkoutLogic.restChoices.min { abs($0 - seconds) < abs($1 - seconds) } ?? seconds)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Picker(title, selection: $seconds) {
                ForEach(WorkoutLogic.restChoices, id: \.self) { s in
                    Text(s == 0 ? "Off" : Fmt.clock(TimeInterval(s))).tag(s)
                }
            }
            .pickerStyle(.wheel)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(seconds); dismiss() } }
            }
        }
        .presentationDetents([.height(300)])
        .presentationBackground(Theme.bg)
    }
}
