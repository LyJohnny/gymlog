import GymCore
import SwiftData
import SwiftUI

/// Exercises tab: searchable A-Z list, body part + category filters, times performed, new/edit/delete.
struct ExercisesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var path: [Exercise] = []
    @State private var search = ""
    @State private var bodyPart: BodyPart?
    @State private var category: ExerciseCategory?
    @State private var counts: [String: Int] = [:]
    @State private var editing: Exercise?
    @State private var creating = false
    @State private var pendingDelete: Exercise?
    @State private var blockedDelete: Exercise?
    private let debugScreen: String?

    init(debugScreen: String? = nil) {
        self.debugScreen = debugScreen
        #if DEBUG
        if debugScreen == nil { HistoryDebug.presentIfRequested() }
        #endif
    }

    private var filtered: [Exercise] {
        exercises.filter { e in
            (bodyPart == nil || e.bodyPart == bodyPart) && (category == nil || e.category == category)
                && (search.isEmpty || e.name.localizedStandardContains(search))
        }
    }

    /// Exercises he has actually done, most performed first (137 of the 158 library entries were never used, so A-Z
    /// alone buries his 21 machines among "-" rows).
    private var used: [Exercise] {
        filtered.filter { (counts[$0.name] ?? 0) > 0 }
            .sorted { (counts[$0.name] ?? 0, $1.name) > (counts[$1.name] ?? 0, $0.name) }
    }

    private var sections: [(letter: String, items: [Exercise])] {
        let groups = Dictionary(grouping: filtered.filter { (counts[$0.name] ?? 0) == 0 }) { e -> String in
            let first = e.name.prefix(1).uppercased()
            return first.rangeOfCharacter(from: .letters) == nil ? "#" : first
        }
        return groups.keys.sorted().map { ($0, groups[$0]!) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                filterBar
                    .listRowBackground(Theme.bg)
                    .listRowSeparator(.hidden)
                if filtered.isEmpty {
                    Text(exercises.isEmpty ? "No exercises yet." : "No exercises match these filters.")
                        .foregroundStyle(Theme.textDim)
                        .listRowBackground(Theme.bg)
                }
                ForEach([(letter: "Used (\(used.count))", items: used)].filter { !$0.items.isEmpty } + sections, id: \.letter) { section in
                    Section {
                        ForEach(section.items) { exercise in
                            NavigationLink(value: exercise) { row(exercise) }
                                .listRowBackground(Theme.bg)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                .swipeActions {
                                    Button("Delete", systemImage: "trash") { requestDelete(exercise) }.tint(Theme.danger)
                                    Button("Edit", systemImage: "pencil") { editing = exercise }.tint(Theme.accent)
                                }
                                .contextMenu {
                                    Button("Edit", systemImage: "pencil") { editing = exercise }
                                    Button("Delete", systemImage: "trash", role: .destructive) { requestDelete(exercise) }
                                }
                        }
                    } header: {
                        Text(section.letter).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textDim)
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Exercises")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New") { creating = true }
                }
            }
            .navigationDestination(for: Exercise.self) { ExerciseDetailView(exercise: $0) }
            .sheet(isPresented: $creating) { ExerciseEditView(exercise: nil) }
            .sheet(item: $editing) { ExerciseEditView(exercise: $0) }
            .confirmationDialog("Delete \(pendingDelete?.name ?? "")?",
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: pendingDelete) { e in
                Button("Delete Exercise", role: .destructive) {
                    try? DataReset.delete(e, context: context, photosDirectory: MediaLibrary.photosDirectory)
                    pendingDelete = nil
                }
            } message: { _ in
                Text("It has no history. This can't be undone.")
            }
            .alert("Can't delete \(blockedDelete?.name ?? "")",
                   isPresented: Binding(get: { blockedDelete != nil }, set: { if !$0 { blockedDelete = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(blockedMessage)
            }
            .task(id: exercises.count) { await loadCounts() }
            .onAppear {
                Task { await loadCounts() }
                applyDebugScreen()
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Any body part") { bodyPart = nil }
                ForEach(BodyPart.allCases, id: \.self) { p in Button(p.displayName) { bodyPart = p } }
            } label: {
                filterChip(bodyPart?.displayName ?? "Any Body Part", active: bodyPart != nil)
            }
            Menu {
                Button("Any category") { category = nil }
                ForEach(ExerciseCategory.allCases, id: \.self) { c in Button(c.displayName) { category = c } }
            } label: {
                filterChip(category?.displayName ?? "Any Category", active: category != nil)
            }
            Spacer()
        }
    }

    private func filterChip(_ text: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(active ? .white : Theme.accent)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(active ? Theme.accent : Theme.accentTint, in: Capsule())
        .contentShape(Capsule())
        .frame(minHeight: 44)
    }

    /// UI tests (`-gymlogThumbIDs YES`) read which kind of thumbnail a row shows; otherwise the thumbnail stays out of
    /// the row's VoiceOver label.
    private static let thumbIdentifier: String? = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "gymlogThumbIDs") ? "exerciseThumb" : nil
        #else
        return nil
        #endif
    }()

    private func row(_ e: Exercise) -> some View {
        HStack(spacing: 12) {
            ExerciseThumb(exercise: e, identifier: Self.thumbIdentifier)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                Text(e.bodyPart.displayName).font(.system(size: 14)).foregroundStyle(Theme.textDim)
            }
            // Separator starts under the name whether the thumbnail is a picture or a letter tile.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer()
            let n = counts[e.name] ?? 0
            Text(n == 0 ? "-" : "\(n)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textDim)
                .accessibilityLabel(HistoryFmt.plural(n, "time") + " performed")
        }
        .padding(.vertical, 2)
    }

    private var blockedMessage: String {
        guard let e = blockedDelete else { return "" }
        let n = counts[e.name] ?? e.workoutEntries.count
        if n > 0 { return "It's in \(HistoryFmt.plural(n, "workout")) of your history. Deleting it would break those workouts." }
        return "It's used in a template. Remove it from the template first."
    }

    private func requestDelete(_ e: Exercise) {
        if !e.workoutEntries.isEmpty || !e.templateEntries.isEmpty { blockedDelete = e } else { pendingDelete = e }
    }

    /// Counts on a background context so scrolling the list never waits on 1,300+ workouts.
    private func loadCounts() async {
        let container = context.container
        counts = await Task.detached(priority: .userInitiated) {
            HistoryStats.timesPerformed(in: ModelContext(container))
        }.value
    }

    private func applyDebugScreen() {
        #if DEBUG
        guard let debugScreen, path.isEmpty else { return }
        if debugScreen == "exercises" {
            search = UserDefaults.standard.string(forKey: "gymlogSearch") ?? ""
            return
        }
        let target: Exercise?
        if debugScreen == "exerciseEmpty" {
            target = exercises.first { $0.workoutEntries.isEmpty }
        } else {
            // `-gymlogExercise "<exact name>"` picks another exercise (media screenshots).
            let name = UserDefaults.standard.string(forKey: "gymlogExercise") ?? "Chest Press (Machine)"
            target = exercises.first { $0.name == name }
        }
        if let target { path = [target] }
        #endif
    }
}
