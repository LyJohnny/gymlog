import GymCore
import SwiftUI
import WatchKit

/// Current set: exercise, "Set 2 of 4", weight and reps (tap one, turn the Digital Crown), big Done. Scroll for the
/// set list and Finish.
struct ActiveSetView: View {
    let store: WatchStore
    let heartRate: Double?

    private enum Field { case weight, reps }
    @FocusState private var focus: Field?
    @State private var weight: Double = 0
    @State private var reps: Double = 0
    @State private var touched: Set<Field> = []
    @State private var confirmFinish = false

    private var snapshot: WatchSnapshot { store.snapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let next = snapshot.nextSet, let active = snapshot.active {
                    header(exercise: next.exercise, set: next.set, pos: next.position)
                    HStack(spacing: 6) {
                        valueField(.weight, text: valueText(weight, has: next.set.shownWeight != nil || touched.contains(.weight)),
                                   unit: WeightUnit.current.label, range: 0...WeightUnit.current.display(ValueLimits.weight.upperBound),
                                   step: next.exercise.weightStep)
                        valueField(.reps, text: valueText(reps, has: next.set.shownReps != nil || touched.contains(.reps)), unit: "reps",
                                   range: 0...200, step: 1)
                    }
                    Button { done(next.set) } label: { Label("Done", systemImage: "checkmark") }
                        .buttonStyle(WatchButtonStyle(kind: .good, height: 48))
                        .onAppear { load(next.set) }
                        .onChange(of: next.set) { old, new in
                            if old.id == new.id { sync(new) } else { load(new) }
                        }
                    PhoneStatusLabel(isReachable: store.isReachable, detail: "Sets are kept and sent later.")
                        .padding(.top, 4)
                    setList(active)
                    Button("Finish") { finishTapped() }
                        .buttonStyle(WatchButtonStyle(kind: .quiet))
                        .padding(.top, 4)
                } else if let active = snapshot.active {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("All sets done").font(.system(size: 20, weight: .bold)).foregroundStyle(WatchTheme.text)
                        Text(active.name).font(.system(size: 13)).foregroundStyle(WatchTheme.textDim)
                    }
                    Button("Finish") { finishTapped() }
                        .buttonStyle(WatchButtonStyle(kind: .good, height: 48))
                    PhoneStatusLabel(isReachable: store.isReachable, detail: "Sets are kept and sent later.")
                    setList(active)
                }
            }
            .padding(.horizontal, 4)
        }
        .confirmationDialog("Finish workout?", isPresented: $confirmFinish) {
            Button("Finish, skip \(snapshot.remainingSetCount) left") { finish() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("\(snapshot.remainingSetCount) \(snapshot.remainingSetCount == 1 ? "set is" : "sets are") not done.")
        }
    }

    private func header(exercise: WatchSnapshot.Exercise, set: WatchSnapshot.SetItem, pos: WatchSnapshot.Position) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(exercise.name)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                if store.restOver { Text("Rest over").fontWeight(.semibold).foregroundStyle(WatchTheme.good) }
                Text("Set \(pos.number) of \(pos.count)")
                if let letter = set.type.letter {
                    Text(letter).foregroundStyle(set.type == .warmup ? WatchTheme.warmup : set.type == .drop ? WatchTheme.drop : WatchTheme.danger)
                }
                Spacer(minLength: 2)
                WorkoutStatus(isReachable: store.isReachable, bpm: heartRate)
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(WatchTheme.textDim)
        }
    }

    private func valueField(_ field: Field, text: String, unit: String, range: ClosedRange<Double>, step: Double) -> some View {
        let binding = Binding<Double>(
            get: { field == .weight ? weight : reps },
            set: { v in
                touched.insert(field)
                if field == .weight { weight = v } else { reps = v.rounded() }
            })
        return VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 30, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit).font(.system(size: 11)).foregroundStyle(WatchTheme.textDim)
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(WatchTheme.field, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(focus == field ? WatchTheme.accent : WatchTheme.fieldBorder, lineWidth: focus == field ? 2 : 1))
        .focusable(true)
        .focused($focus, equals: field)
        .digitalCrownRotation(binding, from: range.lowerBound, through: range.upperBound, by: step,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onTapGesture { focus = field }
        .accessibilityLabel("\(unit) \(text)")
    }

    private func setList(_ active: WatchSnapshot.ActiveWorkout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(active.exercises.enumerated()), id: \.offset) { _, exercise in
                Text(exercise.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchTheme.text)
                    .padding(.top, 6)
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { i, set in
                    HStack {
                        Text(set.type.letter ?? "\(i + 1)").frame(width: 18, alignment: .leading)
                            .foregroundStyle(set.isDone ? WatchTheme.doneFaint : WatchTheme.textDim)
                        Text(set.target)
                            .foregroundStyle(set.isDone ? WatchTheme.text : WatchTheme.textDim)
                        Spacer()
                        if set.isDone { Image(systemName: "checkmark").foregroundStyle(WatchTheme.good) }
                    }
                    .font(.system(size: 13).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(set.isDone ? WatchTheme.goodRow : .clear, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func valueText(_ value: Double, has: Bool) -> String { has ? Fmt.plain(value) : "-" }

    private func load(_ set: WatchSnapshot.SetItem) {
        touched = []
        focus = nil
        sync(set)
    }

    /// Follows values typed on the phone, except a field changed here.
    private func sync(_ set: WatchSnapshot.SetItem) {
        if !touched.contains(.weight) { weight = WeightUnit.current.display(set.shownWeight ?? 0) }
        if !touched.contains(.reps) { reps = Double(set.shownReps ?? 0) }
    }

    private func done(_ set: WatchSnapshot.SetItem) {
        // Only what was changed here; the phone fills the rest from its own values, which may be newer than ours.
        let w: Double? = touched.contains(.weight) ? WeightUnit.current.pounds(weight) : nil
        let r: Int? = touched.contains(.reps) ? Int(reps) : nil
        guard let workoutID = snapshot.active?.id else { return }
        WKInterfaceDevice.current().play(.click)
        store.send(.completeSet(workoutID: workoutID, setID: set.id, weight: w, reps: r))
    }

    private func finishTapped() {
        if snapshot.remainingSetCount > 0 { confirmFinish = true } else { finish() }
    }

    private func finish() {
        guard let workoutID = snapshot.active?.id else { return }
        store.send(.finish(workoutID: workoutID, discardUnfinished: true))
    }
}
