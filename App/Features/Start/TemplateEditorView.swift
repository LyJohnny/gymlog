import GymCore
import SwiftData
import SwiftUI

/// Create or edit a template: name, exercises, and per set weight / reps / rest. Saves on "Save" only.
struct TemplateEditorView: View {
    /// nil = new template.
    let template: WorkoutTemplate?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkoutSession.self) private var session
    @State private var name = ""
    @State private var exercises: [DraftExercise] = []
    @State private var picking = false
    @State private var loaded = false

    struct DraftSet: Identifiable {
        let id = UUID()
        var type: SetType = .normal
        var weight: Double?
        var reps: Int?
        var rest: Int
    }

    struct DraftExercise: Identifiable {
        let id = UUID()
        let exercise: Exercise
        var notes = ""
        var sets: [DraftSet]
    }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Template name", text: $name)
                        .font(.system(size: 18, weight: .semibold))
                }
                ForEach($exercises) { $ex in
                    Section {
                        HStack {
                            Text("Set").frame(width: 34)
                            Text("lbs").frame(maxWidth: .infinity)
                            Text("Reps").frame(maxWidth: .infinity)
                            Text("Rest").frame(width: 76)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                        ForEach($ex.sets) { $set in
                            setRow($set, number: (ex.sets.firstIndex { $0.id == set.id } ?? 0) + 1)
                        }
                        .onDelete { ex.sets.remove(atOffsets: $0) }
                        Button("+ Add Set") {
                            let last = ex.sets.last
                            ex.sets.append(DraftSet(weight: last?.weight, reps: last?.reps, rest: last?.rest ?? session.settings.defaultRest))
                        }
                    } header: {
                        HStack {
                            Text(ex.exercise.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).textCase(nil)
                            Spacer()
                            Button(role: .destructive) {
                                exercises.removeAll { $0.id == ex.id }
                            } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Remove \(ex.exercise.name)")
                        }
                    }
                }
                .onMove { exercises.move(fromOffsets: $0, toOffset: $1) }
                Section {
                    Button("Add Exercises") { picking = true }
                        .buttonStyle(.primary(.tint))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(template == nil ? "New Template" : "Edit Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(); dismiss() }.disabled(!canSave) }
            }
            .sheet(isPresented: $picking) {
                ExercisePickerView(title: "Add Exercises", multiple: true) { picked in
                    for exercise in picked { exercises.append(draft(for: exercise)) }
                }
            }
        }
        .presentationBackground(Theme.bg)
        .onAppear(perform: load)
    }

    private func setRow(_ set: Binding<DraftSet>, number: Int) -> some View {
        HStack {
            Text(set.wrappedValue.type.letter ?? "\(number)").frame(width: 34).font(.system(size: 15, weight: .semibold))
            TextField("lbs", value: set.weight, format: .number)
                .keyboardType(.decimalPad).multilineTextAlignment(.center)
                .padding(.vertical, 6).background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
            TextField("reps", value: set.reps, format: .number)
                .keyboardType(.numberPad).multilineTextAlignment(.center)
                .padding(.vertical, 6).background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
            Picker("Rest", selection: set.rest) {
                ForEach(WorkoutLogic.restChoices, id: \.self) { s in
                    Text(s == 0 ? "Off" : Fmt.clock(TimeInterval(s))).tag(s)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 76)
        }
    }

    /// New exercise: as many sets as last time with last time's values, else 3 empty sets.
    private func draft(for exercise: Exercise) -> DraftExercise {
        let previous = Stats.previousSets(for: exercise)
        let rest = exercise.defaultRestSeconds ?? session.settings.defaultRest
        let sets = previous.isEmpty
            ? (0..<3).map { _ in DraftSet(rest: rest) }
            : previous.map { DraftSet(type: $0.type, weight: $0.weight, reps: $0.reps, rest: $0.restSeconds) }
        return DraftExercise(exercise: exercise, sets: sets)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let template else { return }
        name = template.name
        exercises = template.sortedExercises.compactMap { te in
            guard let exercise = te.exercise else { return nil }
            return DraftExercise(exercise: exercise, notes: te.notes, sets: te.sortedSets.map {
                DraftSet(type: $0.type, weight: $0.weight, reps: $0.reps, rest: $0.restSeconds)
            })
        }
    }

    private func save() {
        let target: WorkoutTemplate
        if let template {
            target = template
            for te in target.exercises { context.delete(te) }
            target.exercises.removeAll()
        } else {
            let maxOrder = (try? context.fetch(FetchDescriptor<WorkoutTemplate>()).map(\.sortOrder).max()) ?? nil
            target = WorkoutTemplate(name: "", sortOrder: (maxOrder ?? -1) + 1)
            context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        for (i, ex) in exercises.enumerated() {
            let te = TemplateExercise(order: i, exercise: ex.exercise, notes: ex.notes)
            target.exercises.append(te)
            for (j, s) in ex.sets.enumerated() {
                te.sets.append(TemplateSet(order: j, type: s.type, weight: s.weight, reps: s.reps, restSeconds: s.rest))
            }
        }
        try? context.save()
    }
}

/// Template writes used by the Start screen's card menu.
@MainActor
enum TemplateActions {
    static func duplicate(_ template: WorkoutTemplate, in context: ModelContext) {
        let copy = WorkoutTemplate(name: template.name + " (copy)", folderName: template.folderName, notes: template.notes,
                                   sortOrder: template.sortOrder + 1)
        context.insert(copy)
        for te in template.sortedExercises {
            let nte = TemplateExercise(order: te.order, exercise: te.exercise, notes: te.notes)
            copy.exercises.append(nte)
            for s in te.sortedSets {
                nte.sets.append(TemplateSet(order: s.order, type: s.type, weight: s.weight, reps: s.reps, seconds: s.seconds,
                                            restSeconds: s.restSeconds))
            }
        }
        try? context.save()
    }

    static func rename(_ template: WorkoutTemplate, to name: String, in context: ModelContext) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        template.name = trimmed
        try? context.save()
    }

    static func delete(_ template: WorkoutTemplate, in context: ModelContext) {
        context.delete(template)
        try? context.save()
    }
}
