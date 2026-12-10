import GymCore
import SwiftData
import SwiftUI

/// Searchable exercise list. `multiple`: check several then "Add (n)"; otherwise a tap picks one and closes.
struct ExercisePickerView: View {
    let title: String
    let multiple: Bool
    let onPick: ([Exercise]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var selected: [Exercise] = []

    private var filtered: [Exercise] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return exercises }
        return exercises.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.bodyPart.displayName.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { exercise in
                Button {
                    if multiple {
                        if let i = selected.firstIndex(where: { $0 === exercise }) { selected.remove(at: i) } else { selected.append(exercise) }
                    } else {
                        onPick([exercise])
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 12) {
                        ExerciseThumb(exercise: exercise)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(exercise.bodyPart.displayName).font(.system(size: 13)).foregroundStyle(Theme.textDim)
                        }
                        // Separator starts under the name whether the thumbnail is a picture or a letter tile.
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                        Spacer()
                        if selected.contains(where: { $0 === exercise }) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .listRowBackground(Theme.bg)
                .listRowSeparatorTint(Theme.cardBorder)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .overlay {
                if filtered.isEmpty { ContentUnavailableView.search(text: search) }
            }
            // While searching, iOS 26 puts the search field in place of the toolbar (the top "Add" disappears), so
            // the selection gets its own button above the keyboard.
            .safeAreaInset(edge: .bottom) {
                if multiple && !selected.isEmpty {
                    Button("Add \(selected.count) Exercise\(selected.count == 1 ? "" : "s")") {
                        onPick(selected)
                        dismiss()
                    }
                    .buttonStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.bg)
                    .accessibilityIdentifier("pickerAdd")
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if multiple {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(selected.isEmpty ? "Add" : "Add (\(selected.count))") {
                            onPick(selected)
                            dismiss()
                        }
                        .disabled(selected.isEmpty)
                    }
                }
            }
        }
        .presentationBackground(Theme.bg)
    }
}
