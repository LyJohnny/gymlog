import GymCore
import SwiftData
import SwiftUI

/// A finished workout: header, notes, every set (type, weight x reps, est. 1RM, rest taken/planned, PR badges),
/// "Perform Again", and an edit mode (name, start/end, notes, set values, delete sets; PRs recomputed on save).
struct WorkoutDetailView: View {
    let workout: Workout
    @State private var editing: Bool
    @State private var draft: Draft?
    @State private var busyAlert = false
    @State private var confirmDelete = false
    @State private var saveError: String?
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Accessibility text sizes: columns become lines, so numbers and words never break.
    private var stacked: Bool { typeSize.isAccessibilitySize }

    init(workout: Workout, startEditing: Bool = false) {
        self.workout = workout
        _editing = State(initialValue: startEditing)
    }

    var body: some View {
        Group {
            if workout.isDeleted || workout.modelContext == nil {
                Text("This workout was deleted.").foregroundStyle(Theme.textDim)
            } else if editing, draft != nil {
                editView
            } else {
                readView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.bg)
        .navigationTitle(editing ? "Edit Workout" : "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(editing)
        .toolbar { toolbar }
        .onAppear { if editing && draft == nil { draft = Draft(workout) } }
        .alert("A workout is already running", isPresented: $busyAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Finish or cancel the current workout first.")
        }
        .alert("Can't save", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if editing {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { draft = nil; editing = false }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") { save() }.fontWeight(.semibold)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { draft = Draft(workout); editing = true }.tint(Theme.text)
            }
        }
    }

    // MARK: Read

    private var readView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(workout.name)
                        .screenTitle()
                    Label(HistoryFmt.dateTime(workout), systemImage: "calendar")
                    AdaptiveStack(spacing: 18) {
                        Label(Fmt.duration(workout.duration()), systemImage: "clock.fill")
                        Label(Fmt.mass(Stats.volume(workout)), systemImage: "scalemass.fill")
                        let prs = Stats.prCount(workout)
                        Label(HistoryFmt.plural(prs, "PR"), systemImage: "trophy.fill")
                            .foregroundStyle(prs > 0 ? Theme.gold : Theme.textDim)
                    }
                }
                .appFont(14, mono: true)
                .foregroundStyle(Theme.textDim)
                .labelStyle(TightLabelStyle())

                WorkedDiagramCard(workouts: [workout], label: "Muscles worked", identifier: "workoutMuscleDiagram")

                if !workout.notes.isEmpty {
                    Text(workout.notes)
                        .appFont(15)
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardStyle(padding: 12)
                }

                ForEach(workout.sortedEntries) { entry in entrySection(entry) }

                Button("Perform Again") { performAgain() }
                    .buttonStyle(.primary)
                    .padding(.top, 6)
                Button("Delete Workout", role: .destructive) { confirmDelete = true }
                    .buttonStyle(.primary(.plainDanger))
                    .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete Workout", role: .destructive) {
                            HistoryActions.delete(workout, context: context)
                            dismiss()
                        }
                    } message: {
                        Text("This can't be undone.")
                    }
            }
            .padding(16)
        }
    }

    private func entrySection(_ entry: WorkoutExercise) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let exercise = entry.exercise {
                NavigationLink {
                    ExerciseDetailView(exercise: exercise)
                } label: {
                    HStack(spacing: 8) {
                        Text(exercise.name).appFont(17, .semibold).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        RowChevron()
                    }
                    .contentShape(Rectangle())
                }
            } else {
                Text("Deleted exercise").appFont(17, .semibold).foregroundStyle(Theme.textDim)
            }
            if !entry.notes.isEmpty {
                Text(entry.notes).appFont(14).foregroundStyle(Theme.textDim)
            }
            if !stacked {
                HStack {
                    Text("Set").frame(width: 28)
                    Text("Weight × Reps").frame(maxWidth: .infinity, alignment: .leading)
                    Text("1RM").frame(width: 50, alignment: .trailing)
                    Text("Rest").frame(width: 84, alignment: .trailing)
                }
                .appFont(13, .semibold)
                .foregroundStyle(Theme.textDim)
            }
            let sets = entry.sortedSets
            let records = Set(Stats.recordSets(entry).map(\.id))
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                setRow(set, number: sets[..<index].filter { $0.type != .warmup }.count + 1, isRecord: records.contains(set.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 14)
    }

    private func setRow(_ set: SetEntry, number: Int, isRecord: Bool) -> some View {
        let oneRM = Stats.oneRepMax(weight: set.weight ?? 0, reps: set.reps ?? 0)
            .flatMap { $0 > 0 && set.type != .warmup ? Fmt.weight(lb: $0, whole: true) : nil }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: stacked ? .firstTextBaseline : .center) {
                SetMarker(set: set, number: number)
                let columns = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout())
                columns {
                Text(setText(set))
                    .appFont(15, .semibold, mono: true)
                    .foregroundStyle(set.isCompleted ? Theme.text : Theme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("detailSet-\(set.workoutExercise?.order ?? 0)-\(set.order)")
                if stacked {
                    if let oneRM { Text("1RM \(oneRM)") }
                    if restText(set) != "-" { Text("Rest \(restText(set))") }
                } else {
                    Text(oneRM ?? "-").frame(width: 50, alignment: .trailing)
                    Text(restText(set)).frame(width: 84, alignment: .trailing)
                }
                }
            }
            .appFont(14, mono: true)
            .foregroundStyle(Theme.textDim)
            if isRecord { PRBadges(set: set).padding(.leading, 36) }
        }
        .padding(.vertical, 2)
    }

    private func setText(_ set: SetEntry) -> String {
        if set.reps == nil, let s = set.seconds, s > 0 { return Fmt.clock(s) }
        return Fmt.set(weight: set.weight, reps: set.reps).timesSign
    }

    /// "1:32 / 1:40" (taken / planned), just the planned time, or "-".
    private func restText(_ set: SetEntry) -> String {
        switch (set.restTakenSeconds, set.restSeconds) {
        case let (taken?, planned) where planned > 0: "\(Fmt.clock(TimeInterval(taken))) / \(Fmt.clock(TimeInterval(planned)))"
        case let (taken?, _): Fmt.clock(TimeInterval(taken))
        case let (nil, planned) where planned > 0: Fmt.clock(TimeInterval(planned))
        default: "-"
        }
    }

    private func performAgain() {
        switch HistoryActions.performAgain(workout, session: session, context: context) {
        case .busy: busyAlert = true
        case .started: dismiss()
        }
    }

    // MARK: Edit

    struct SetDraft: Identifiable {
        let model: SetEntry
        var weight: String
        var reps: String
        var deleted = false
        /// The weight to save: the stored one while its text is untouched (the field shows it rounded), else what was typed
        /// (in the chosen unit).
        var savedWeight: Double? {
            weight == Self.text(model.weight) ? model.weight : ValueLimits.parseWeight(weight).map(WeightUnit.current.pounds)
        }
        /// A stored lb weight as the field shows it: chosen unit, the phone's decimal separator.
        static func text(_ weight: Double?) -> String {
            weight.map { Fmt.localDecimal(Fmt.plain(WeightUnit.current.display($0))) } ?? ""
        }
        var id: UUID { model.id }
    }

    struct EntryDraft: Identifiable {
        let entry: WorkoutExercise
        var sets: [SetDraft]
        var id: PersistentIdentifier { entry.persistentModelID }
    }

    struct Draft {
        var name: String
        var start: Date
        var end: Date
        var notes: String
        var entries: [EntryDraft]

        init(_ w: Workout) {
            name = w.name
            start = w.startedAt
            end = w.endedAt ?? w.startedAt
            notes = w.notes
            entries = w.sortedEntries.map { e in
                EntryDraft(entry: e, sets: e.sortedSets.map {
                    SetDraft(model: $0, weight: SetDraft.text($0.weight), reps: $0.reps.map(String.init) ?? "")
                })
            }
        }
    }

    private var editView: some View {
        // Save/Cancel clear `draft` while the form's fields can still read it once more (a force unwrap crashed here).
        let fallback = draft ?? Draft(workout)
        let binding = Binding(get: { draft ?? fallback }, set: { if draft != nil { draft = $0 } })
        return Form {
            Section("Workout") {
                TextField("Name", text: binding.name)
                DatePicker("Start", selection: binding.start)
                DatePicker("End", selection: binding.end, in: binding.wrappedValue.start...)
                TextField("Notes", text: binding.notes, axis: .vertical)
                    .lineLimit(1...5)
            }
            .environment(\.timeZone, workout.timeZone) // the clock it was done on, like the header
            .listRowBackground(Theme.card)
            ForEach(binding.entries) { $entry in
                Section(entry.entry.exercise?.name ?? "Deleted exercise") {
                    ForEach($entry.sets) { $set in
                        if !set.deleted {
                            // Accessibility text sizes: the fields go one above the other and grow with the text.
                            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                                 : AnyLayout(HStackLayout(spacing: 10))
                            layout {
                                SetMarker(set: set.model, number: number(of: set, in: entry))
                                TextField(WeightUnit.current.label, text: $set.weight)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.center)
                                    .frame(width: stacked ? 200 : 80).frame(minHeight: 34)
                                    .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                                Text("\(WeightUnit.current.label)  x").foregroundStyle(Theme.textDim)
                                TextField("reps", text: $set.reps)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.center)
                                    .frame(width: stacked ? 200 : 60).frame(minHeight: 34)
                                    .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                                if !stacked { Spacer() }
                                Button(role: .destructive) { set.deleted = true } label: {
                                    Image(systemName: "trash").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete set")
                            }
                        }
                    }
                    if entry.sets.allSatisfy(\.deleted) {
                        Text("All sets deleted: this exercise will be removed.").foregroundStyle(Theme.textDim)
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func number(of set: SetDraft, in entry: EntryDraft) -> Int {
        let visible = entry.sets.filter { !$0.deleted }
        let index = visible.firstIndex { $0.id == set.id } ?? 0
        return visible[..<index].filter { $0.model.type != .warmup }.count + 1
    }

    private func save() {
        guard let draft else { return }
        let name = draft.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { saveError = "Give the workout a name."; return }
        guard draft.end >= draft.start else { saveError = "The end time is before the start."; return }
        for e in draft.entries {
            for s in e.sets where !s.deleted {
                if let problem = ValueLimits.editError(weight: s.weight, reps: s.reps, unit: .current) {
                    saveError = problem
                    return
                }
            }
        }
        workout.name = name
        HistoryEdit.applyTimes(to: workout, start: draft.start, end: draft.end)
        workout.notes = draft.notes
        let exercises = draft.entries.compactMap(\.entry.exercise)
        for e in draft.entries {
            for s in e.sets {
                if s.deleted {
                    e.entry.sets.removeAll { $0.id == s.model.id }
                    context.delete(s.model)
                } else {
                    s.model.weight = s.savedWeight
                    s.model.reps = Int(s.reps)
                }
            }
            for (i, s) in e.entry.sortedSets.enumerated() { s.order = i }
            if e.entry.sets.isEmpty {
                workout.entries.removeAll { $0 === e.entry }
                context.delete(e.entry)
            }
        }
        do { try context.save() } catch { saveError = error.localizedDescription; return }
        HistoryActions.recomputePRs(for: exercises, context: context)
        self.draft = nil
        editing = false
    }
}
