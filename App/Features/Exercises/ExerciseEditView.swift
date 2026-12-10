import GymCore
import SwiftData
import SwiftUI

/// New custom exercise (exercise == nil) or edit an existing one: name, category, body part, notes.
struct ExerciseEditView: View {
    let exercise: Exercise?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category: ExerciseCategory = .machine
    @State private var bodyPart: BodyPart = .other
    @State private var notes = ""
    @State private var error: String?

    init(exercise: Exercise?) {
        self.exercise = exercise
        if let exercise {
            _name = State(initialValue: exercise.name)
            _category = State(initialValue: exercise.category)
            _bodyPart = State(initialValue: exercise.bodyPart)
            _notes = State(initialValue: exercise.notes)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Picker("Category", selection: $category) {
                        ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker("Body Part", selection: $bodyPart) {
                        ForEach(BodyPart.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Notes") {
                    TextField("Instructions, seat height...", text: $notes, axis: .vertical).lineLimit(2...8)
                }
                .listRowBackground(Theme.card)
                if let error {
                    Text(error).foregroundStyle(Theme.danger)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(exercise == nil ? "New Exercise" : "Edit Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let lower = trimmed.lowercased()
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        if all.contains(where: { $0.name.lowercased() == lower && $0.persistentModelID != exercise?.persistentModelID }) {
            error = "An exercise called \"\(trimmed)\" already exists."
            return
        }
        if let exercise {
            exercise.name = trimmed
            exercise.category = category
            exercise.bodyPart = bodyPart
            exercise.notes = notes
        } else {
            context.insert(Exercise(name: trimmed, category: category, bodyPart: bodyPart, notes: notes, isCustom: true))
        }
        do { try context.save(); dismiss() } catch { self.error = error.localizedDescription }
    }
}
