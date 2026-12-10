import GymCore
import SwiftUI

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
                PhoneStatusLabel(isReachable: store.isReachable)
                if let active = snapshot.active, let pos = snapshot.position {
                    let exercise = active.exercises[pos.exerciseIndex]
                    let set = exercise.sets[pos.setIndex]
                    header(exercise: exercise, set: set, pos: pos)
                    HStack(spacing: 6) {
                        valueField(.weight, text: valueText(weight, has: set.shownWeight != nil || touched.contains(.weight)), unit: "lb",
                                   range: 0...2000, step: exercise.weightStep)
                        valueField(.reps, text: valueText(reps, has: set.shownReps != nil || touched.contains(.reps)), unit: "reps",
                                   range: 0...200, step: 1)
                    }
                    Button { done(set) } label: {
                        Text("Done").font(.system(size: 20, weight: .bold)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .tint(WatchTheme.good)
                    .foregroundStyle(WatchTheme.onGood)
                    .frame(maxWidth: .infinity)
                    .onAppear { load(set) }
                    .onChange(of: set.id) { load(set) }
                    setList(active)
                } else if let active = snapshot.active {
                    Text(active.name).font(.headline).foregroundStyle(WatchTheme.accent)
                    Text("All sets done").font(.title3.bold())
                    setList(active)
                }
                Button { finishTapped() } label: { Text("Finish").frame(maxWidth: .infinity) }
                    .tint(WatchTheme.good)
                    .padding(.top, 4)
            }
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
            HStack(alignment: .top) {
                Text(exercise.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WatchTheme.accent)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                HeartRateLabel(bpm: heartRate)
            }
            HStack(spacing: 4) {
                Text("Set \(pos.number) of \(pos.count)")
                if let letter = set.type.letter {
                    Text(letter).foregroundStyle(set.type == .warmup ? WatchTheme.warmup : set.type == .drop ? WatchTheme.drop : WatchTheme.danger)
                }
            }
            .font(.system(size: 13))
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
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(WatchTheme.field, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(focus == field ? WatchTheme.good : WatchTheme.fieldBorder, lineWidth: focus == field ? 2 : 1))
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
                    .foregroundStyle(WatchTheme.accent)
                    .padding(.top, 6)
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { i, set in
                    HStack {
                        Text(set.type.letter ?? "\(i + 1)").frame(width: 18, alignment: .leading)
                        Text(Fmt.set(weight: set.shownWeight, reps: set.shownReps))
                            .foregroundStyle(set.isDone ? WatchTheme.text : WatchTheme.textDim)
                        Spacer()
                        if set.isDone { Image(systemName: "checkmark").foregroundStyle(WatchTheme.good) }
                    }
                    .font(.system(size: 13).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(set.isDone ? WatchTheme.goodRow : .clear, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    private func valueText(_ value: Double, has: Bool) -> String { has ? Fmt.plain(value) : "-" }

    private func load(_ set: WatchSnapshot.SetItem) {
        weight = set.shownWeight ?? 0
        reps = Double(set.shownReps ?? 0)
        touched = []
        focus = nil
    }

    private func done(_ set: WatchSnapshot.SetItem) {
        let w: Double? = set.shownWeight != nil || touched.contains(.weight) ? weight : nil
        let r: Int? = set.shownReps != nil || touched.contains(.reps) ? Int(reps) : nil
        guard let workoutID = snapshot.active?.id else { return }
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
