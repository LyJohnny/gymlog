import GymCore
import SwiftData
import SwiftUI

/// Exercises tab: body-part sections (or "Used first" + A-Z), search, a category filter, a jump row of body-part
/// chips, times performed, new/edit/delete.
struct ExercisesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.isActiveTab) private var isActiveTab
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var path: [Exercise] = []
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var category: ExerciseCategory?
    @State private var counts: [String: Int] = [:]
    @State private var editing: Exercise?
    @State private var creating = false
    @State private var pendingDelete: Exercise?
    @State private var blockedDelete: Exercise?
    @AppStorage(ExercisesView.modeKey) private var modeRaw = ListMode.bodyPart.rawValue
    private let debugScreen: String?

    enum ListMode: String, CaseIterable {
        case bodyPart, usedFirst
        var title: String { self == .bodyPart ? "By Body Part" : "Used First" }
    }

    static let modeKey = "exerciseListMode"
    #if DEBUG
    private static var didResetForTests = false
    #endif

    init(debugScreen: String? = nil) {
        self.debugScreen = debugScreen
        #if DEBUG
        if debugScreen == nil { HistoryDebug.presentIfRequested() }
        // UI tests launch with `-gymlogScreen start` and expect body-part mode, whatever an earlier test left.
        if HistoryDebug.current == "start", !Self.didResetForTests {
            Self.didResetForTests = true
            UserDefaults.standard.set(ListMode.bodyPart.rawValue, forKey: Self.modeKey)
        }
        #endif
    }

    private var mode: ListMode { ListMode(rawValue: modeRaw) ?? .bodyPart }

    /// Category filter only (search is applied per mode). Body parts are the sections, reached with the jump chips.
    private var filteredNoSearch: [Exercise] {
        exercises.filter { category == nil || $0.category == category }
    }

    private var filtered: [Exercise] {
        filteredNoSearch.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
    }

    /// One list section: `title` nil = no header (search results in body-part mode); `bodyPart` set = jump target.
    struct ListSection {
        let id: String
        let title: String?
        let bodyPart: BodyPart?
        let items: [Exercise]
    }

    private var listSections: [ListSection] {
        switch mode {
        case .usedFirst:
            return ([(letter: "Used (\(used.count))", items: used)].filter { !$0.items.isEmpty } + sections)
                .map { ListSection(id: $0.letter, title: $0.letter, bodyPart: nil, items: $0.items) }
        case .bodyPart:
            return BodyPartGrouping.exerciseSections(filteredNoSearch, search: search, name: \.name,
                                                     bodyPart: \.bodyPart, uses: { counts[$0.name] ?? 0 })
                .map { s in
                    ListSection(id: s.bodyPart?.rawValue ?? "results", title: s.bodyPart.map { "\($0.displayName)  \(s.items.count)" },
                                bodyPart: s.bodyPart, items: s.items)
                }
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
            ScrollViewReader { proxy in
            let sections = listSections
            List {
                VStack(spacing: 4) {
                    ScreenHeader(title: "Exercises") {
                        HeaderIconButton(systemImage: "plus", label: "New", identifier: "newExercise") { creating = true }
                    }
                    SearchField(prompt: "Search exercises", text: $search, focused: $searchFocused)
                }
                .listRowBackground(Theme.bg)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                filterBar
                    .listRowBackground(Theme.bg)
                    .listRowSeparator(.hidden)
                let jumps = sections.compactMap(\.bodyPart)
                if jumps.count > 1 {
                    jumpRow(jumps, proxy: proxy)
                        .listRowBackground(Theme.bg)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                }
                if filtered.isEmpty {
                    Text(exercises.isEmpty ? "No exercises yet." : "No exercises match these filters.")
                        .foregroundStyle(Theme.textDim)
                        .listRowBackground(Theme.bg)
                }
                ForEach(sections, id: \.id) { section in
                    if let title = section.title {
                        Section {
                            rows(section.items, inBodyPartSection: section.bodyPart != nil)
                        } header: {
                            Overline(title)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("section-\(section.id)")
                                .id("section-\(section.id)")
                        }
                    } else {
                        Section { rows(section.items, inBodyPartSection: false) }
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .scrollDismissesKeyboard(.immediately)
            .toolbar(.hidden, for: .navigationBar)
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
            .onChange(of: isActiveTab) { _, active in if active { Task { await loadCounts() } } }
            .onAppear {
                Task { await loadCounts() }
                applyDebugScreen()
            }
            }
        }
        #if DEBUG
        .overlay(alignment: .topLeading) { FrameProbe(id: "exercises").padding(.top, 300) }
        #endif
    }

    private func rows(_ items: [Exercise], inBodyPartSection: Bool) -> some View {
        ForEach(items) { exercise in
            NavigationLink(value: exercise) { row(exercise, inBodyPartSection: inBodyPartSection) }
                .listRowBackground(Theme.bg)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowSeparatorTint(Theme.cardBorder)
                .swipeActions {
                    Button("Delete", systemImage: "trash") { requestDelete(exercise) }.tint(Theme.danger)
                    Button("Edit", systemImage: "pencil") { editing = exercise }.tint(Theme.accent)
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { editing = exercise }
                    Button("Delete", systemImage: "trash", role: .destructive) { requestDelete(exercise) }
                }
        }
    }

    /// Body-part chips that scroll to that section.
    private func jumpRow(_ parts: [BodyPart], proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(parts, id: \.self) { part in
                    Button {
                        withAnimation { proxy.scrollTo("section-\(part.rawValue)", anchor: .top) }
                    } label: {
                        JumpChipLabel(text: part.displayName)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Jump to \(part.displayName)")
                    .accessibilityIdentifier("jump-\(part.displayName)")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Any category") { category = nil }
                ForEach(ExerciseCategory.allCases, id: \.self) { c in Button(c.displayName) { category = c } }
            } label: {
                filterChip(category?.displayName ?? "Any Category", active: category != nil)
            }
            Spacer()
            Menu {
                Picker("Order", selection: $modeRaw) {
                    ForEach(ListMode.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            } label: {
                ChipLabel(systemImage: "arrow.up.arrow.down").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Order exercises")
            .accessibilityValue(mode.title)
            .accessibilityIdentifier("exerciseOrder")
        }
    }

    private func filterChip(_ text: String, active: Bool) -> some View { FilterChipLabel(text: text, active: active) }

    /// UI tests (`-gymlogThumbIDs YES`) read which kind of thumbnail a row shows; otherwise the thumbnail stays out of
    /// the row's VoiceOver label.
    private static let thumbIdentifier: String? = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "gymlogThumbIDs") ? "exerciseThumb" : nil
        #else
        return nil
        #endif
    }()

    /// Under a body-part header the second line names the equipment (the header already says the body part); flat
    /// lists (search, Used First) keep the body part.
    @ViewBuilder
    private func row(_ e: Exercise, inBodyPartSection: Bool) -> some View {
        if typeSize.isAccessibilitySize { stackedRow(e, inBodyPartSection: inBodyPartSection) }
        else { sideBySideRow(e, inBodyPartSection: inBodyPartSection) }
    }

    /// Accessibility text sizes: the name gets the whole width, so no word breaks.
    private func stackedRow(_ e: Exercise, inBodyPartSection: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ExerciseThumb(exercise: e, identifier: Self.thumbIdentifier)
            Text(e.name).appFont(16, .semibold).foregroundStyle(Theme.text)
            Text(inBodyPartSection ? e.category.displayName : e.bodyPart.displayName)
                .appFont(13).foregroundStyle(Theme.textDim)
            let n = counts[e.name] ?? 0
            if n > 0 { Text(HistoryFmt.plural(n, "time") + " performed").appFont(13).foregroundStyle(Theme.textDim) }
        }
        .padding(.vertical, 2)
    }

    private func sideBySideRow(_ e: Exercise, inBodyPartSection: Bool) -> some View {
        HStack(spacing: 12) {
            ExerciseThumb(exercise: e, identifier: Self.thumbIdentifier)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).appFont(16, .semibold).foregroundStyle(Theme.text)
                Text(inBodyPartSection ? e.category.displayName : e.bodyPart.displayName)
                    .appFont(13).foregroundStyle(Theme.textDim)
            }
            // Separator starts under the name whether the thumbnail is a picture or a letter tile.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer()
            let n = counts[e.name] ?? 0
            Text(n == 0 ? "-" : "\(n)")
                .appFont(15, .semibold, mono: true)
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

/// Body-part jump chip: a quiet grey pill with a down arrow, so it never reads as a filter menu (those are blue).
struct JumpChipLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.textDim)
        }
        .appFont(14, .semibold)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .background(Theme.field, in: Capsule())
        .contentShape(Capsule())
        .frame(minHeight: 44)
    }
}
