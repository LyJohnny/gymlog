import GymCore
import SwiftData
import SwiftUI

/// Searchable exercise list in body-part sections like the Exercises tab (used exercises first in each); a search
/// shows one flat list. `multiple`: check several then "Add (n)"; otherwise a tap picks one and closes.
struct ExercisePickerView: View {
    let title: String
    let multiple: Bool
    let onPick: ([Exercise]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var selected: [Exercise] = []
    @State private var counts: [String: Int] = [:]

    /// Same sections as the Exercises tab (`BodyPartGrouping`); search also matches the body part ("legs").
    private var sections: [(bodyPart: BodyPart?, items: [Exercise])] {
        BodyPartGrouping.exerciseSections(exercises, search: search, name: \.name, bodyPart: \.bodyPart,
                                          uses: { counts[$0.name] ?? 0 }, alsoMatchBodyPart: true)
    }

    var body: some View {
        NavigationStack {
            let sections = sections
            List {
                ForEach(sections, id: \.bodyPart) { section in
                    if let part = section.bodyPart {
                        Section {
                            rows(section.items, inBodyPartSection: true)
                        } header: {
                            Text("\(part.displayName)  \(section.items.count)")
                                .appFont(13, .semibold).foregroundStyle(Theme.textDim)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("pickerSection-\(part.rawValue)")
                        }
                    } else {
                        Section { rows(section.items, inBodyPartSection: false) }
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .overlay {
                if sections.isEmpty && !exercises.isEmpty { ContentUnavailableView.search(text: search) }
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
        .task { await loadCounts() }
    }

    /// Under a body-part header the second line names the equipment; search results keep the body part.
    private func rows(_ items: [Exercise], inBodyPartSection: Bool) -> some View {
        ForEach(items) { exercise in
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
                        Text(exercise.name).appFont(16, .semibold).foregroundStyle(Theme.text)
                        Text(inBodyPartSection ? exercise.category.displayName : exercise.bodyPart.displayName)
                            .appFont(13).foregroundStyle(Theme.textDim)
                    }
                    // Separator starts under the name whether the thumbnail is a picture or a letter tile.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    Spacer()
                    if selected.contains(where: { $0 === exercise }) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.tabAccent)
                    }
                }
                .contentShape(Rectangle())
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Theme.cardBorder)
        }
    }

    /// Times performed, on a background context (same source as the Exercises tab), for used-first order.
    private func loadCounts() async {
        let container = context.container
        counts = await Task.detached(priority: .userInitiated) {
            HistoryStats.timesPerformed(in: ModelContext(container))
        }.value
    }
}
