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
    @State private var exercises: [TemplateEditing.ExerciseDraft] = []
    @State private var picking = false
    @State private var loaded = false

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Template name", text: $name)
                        .appFont(18, .semibold)
                }
                .listRowBackground(Theme.card)
                ForEach($exercises) { $ex in
                    Section {
                        HStack {
                            Text("Set").frame(width: 34)
                            Text(WeightUnit.current == .lb ? "lbs" : "kg").frame(maxWidth: .infinity)
                            Text("Reps").frame(maxWidth: .infinity)
                            Text("Rest").frame(width: 76)
                        }
                        .appFont(13, .semibold)
                        .foregroundStyle(Theme.textDim)
                        ForEach($ex.sets) { $set in
                            setRow($set, number: (ex.sets.firstIndex { $0.id == set.id } ?? 0) + 1)
                        }
                        .onDelete { ex.sets.remove(atOffsets: $0) }
                        Button("+ Add Set") {
                            let last = ex.sets.last
                            ex.sets.append(.init(weight: last?.weight, reps: last?.reps, seconds: last?.seconds,
                                                 rest: last?.rest ?? session.settings.defaultRest))
                        }
                    } header: {
                        HStack {
                            Text(ex.exercise.name).rowTitle().foregroundStyle(Theme.text).textCase(nil)
                            Spacer()
                            Button(role: .destructive) {
                                exercises.removeAll { $0.id == ex.id }
                            } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Remove \(ex.exercise.name)")
                        }
                    }
                    .listRowBackground(Theme.card)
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

    private func setRow(_ set: Binding<TemplateEditing.SetDraft>, number: Int) -> some View {
        HStack {
            Text(set.wrappedValue.type.letter ?? "\(number)").frame(width: 34).appFont(15, .semibold)
            // Stored lb, typed in the chosen unit.
            let unit = WeightUnit.current
            TextField(unit == .lb ? "lbs" : "kg", value: Binding(get: { set.wrappedValue.weight.map(unit.display) },
                                                                 set: { new in
                                                                     // Only a real edit writes: re-saving the shown (rounded) kg would nudge 90 lb to 89.99.
                                                                     guard new != set.wrappedValue.weight.map(unit.display) else { return }
                                                                     set.wrappedValue.weight = new.map(unit.pounds) }),
                      format: .number)
                .keyboardType(.decimalPad).multilineTextAlignment(.center)
                .padding(.vertical, 6).background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            TextField("reps", value: set.reps, format: .number)
                .keyboardType(.numberPad).multilineTextAlignment(.center)
                .padding(.vertical, 6).background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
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
    private func draft(for exercise: Exercise) -> TemplateEditing.ExerciseDraft {
        let previous = Stats.previousSets(for: exercise)
        let rest = exercise.defaultRestSeconds ?? session.settings.defaultRest
        let sets = previous.isEmpty
            ? (0..<3).map { _ in TemplateEditing.SetDraft(rest: rest) }
            : previous.map { TemplateEditing.SetDraft(type: $0.type, weight: $0.weight, reps: $0.reps, seconds: $0.seconds,
                                                      rest: $0.restSeconds) }
        return TemplateEditing.ExerciseDraft(exercise: exercise, sets: sets)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let template else { return }
        name = template.name
        exercises = TemplateEditing.drafts(of: template)
    }

    /// Updates the template in place (`TemplateEditing.apply`): surviving rows keep their ids, so a workout running from
    /// this template still merges into the right sets.
    private func save() {
        let target: WorkoutTemplate
        if let template {
            target = template
        } else {
            let maxOrder = (try? context.fetch(FetchDescriptor<WorkoutTemplate>()).map(\.sortOrder).max()) ?? nil
            target = WorkoutTemplate(name: "", sortOrder: (maxOrder ?? -1) + 1)
            context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        TemplateEditing.apply(exercises, to: target, in: context)
        context.saveOrReport()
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
        context.saveOrReport()
    }

    static func rename(_ template: WorkoutTemplate, to name: String, in context: ModelContext) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        template.name = trimmed
        context.saveOrReport()
    }

    static func delete(_ template: WorkoutTemplate, in context: ModelContext) {
        context.delete(template)
        context.saveOrReport()
    }
}
