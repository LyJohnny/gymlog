import GymCore
import SwiftData
import SwiftUI

/// Type and sizes of the Exercises list (design spec A and D) in one place, to swap for the shared tokens.
private extension View {
    func exerciseRowTitle() -> some View { appFont(17, .medium).foregroundStyle(Theme.text) }
    func exerciseRowSub() -> some View { appFont(14).foregroundStyle(Theme.textDim) }
    func exerciseRowValue() -> some View { appFont(15, .semibold, mono: true).foregroundStyle(Theme.textDim) }
    func exerciseSectionTitle() -> some View { appFont(20, .semibold).tracking(-0.3).foregroundStyle(Theme.text) }
}

private enum ExerciseListMetrics {
    static let rowHeight: CGFloat = 64
    static let headerHeight: CGFloat = 36
}

/// Exercises tab: A–Z (most used on top, a letter strip on the edge), by body part or by equipment (jump chips),
/// search, times performed, new/edit/delete.
struct ExercisesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var path: [Exercise] = []
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var counts: [String: Int] = [:]
    @State private var editing: Exercise?
    @State private var creating = false
    @State private var pendingDelete: Exercise?
    @State private var blockedDelete: Exercise?
    @State private var sectionCache = ExerciseSectionCache()
    @AppStorage(ExercisesView.modeKey) private var modeRaw = ExerciseListMode.az.rawValue
    private let debugScreen: String?

    static let modeKey = "exerciseListMode"
    #if DEBUG
    private static var didResetForTests = false
    #endif

    init(debugScreen: String? = nil) {
        self.debugScreen = debugScreen
        #if DEBUG
        if debugScreen == nil { HistoryDebug.presentIfRequested() }
        // UI tests launch with `-gymlogScreen start` and expect the default order, whatever an earlier test left.
        if HistoryDebug.current == "start", !Self.didResetForTests {
            Self.didResetForTests = true
            UserDefaults.standard.removeObject(forKey: Self.modeKey)
        }
        #endif
    }

    private var mode: Binding<ExerciseListMode> {
        Binding(get: { ExerciseListMode(rawValue: modeRaw) ?? .az }, set: { modeRaw = $0.rawValue })
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            let sections = sectionCache.sections(exercises, counts: counts, mode: mode.wrappedValue, search: search)
            let letters = sections.filter(\.isLetter).map(\.id)
            // Not at accessibility text sizes: the names need the width.
            let showIndex = letters.count > 1 && !searchFocused && !typeSize.isAccessibilitySize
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
                PillPicker(selection: mode, items: ExerciseListMode.allCases.map { ($0, $0.title) })
                    .listRowBackground(Theme.bg)
                    .listRowSeparator(.hidden)
                if mode.wrappedValue != .az, search.isEmpty, sections.count > 1 {
                    jumpRow(sections, proxy: proxy)
                        .listRowBackground(Theme.bg)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                }
                if sections.isEmpty {
                    Text(exercises.isEmpty ? "No exercises yet." : "No exercises match \"\(search)\".")
                        .foregroundStyle(Theme.textDim)
                        .listRowBackground(Theme.bg)
                }
                ForEach(sections, id: \.id) { section in
                    if let title = section.title {
                        Section {
                            rows(section.items, showIndex: showIndex)
                        } header: {
                            header(title, count: mode.wrappedValue == .az ? nil : section.items.count)
                                .accessibilityIdentifier("section-\(section.id)")
                                .id("section-\(section.id)")
                        }
                    } else {
                        Section { rows(section.items, showIndex: false) }
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if showIndex {
                    ExerciseIndexStrip(letters: letters) { proxy.scrollTo("section-\($0)", anchor: .top) }
                }
            }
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
            .task(id: exercises.count) {
                ExerciseThumb.prepare(exercises, scale: displayScale)
                await loadCounts()
            }
            .onTabShown { await loadCounts() }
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

    /// "C", or "Legs" with its count at the right. Opaque: iOS 26 draws nothing behind a pinned header.
    private func header(_ title: String, count: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).exerciseSectionTitle()
            Spacer(minLength: 0)
            if let count { Text("\(count)").exerciseRowValue() }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: ExerciseListMetrics.headerHeight)
        .background(Theme.bg)
        .listRowInsets(EdgeInsets())
        .accessibilityElement()
        .accessibilityLabel(count.map { "\(title), \(HistoryFmt.plural($0, "exercise"))" } ?? title)
        .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ items: [Exercise], showIndex: Bool) -> some View {
        ForEach(items) { exercise in
            NavigationLink(value: exercise) { row(exercise) }
                .listRowBackground(Theme.bg)
                .navigationLinkIndicatorVisibility(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: showIndex ? ExerciseIndexStrip.lane : 16))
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

    /// Chips that scroll to a body part or a kind of equipment.
    private func jumpRow(_ sections: [ExerciseListSection], proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections, id: \.id) { section in
                    let title = section.title ?? ""
                    Button {
                        withAnimation { proxy.scrollTo("section-\(section.id)", anchor: .top) }
                    } label: {
                        JumpChipLabel(text: title)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Jump to \(title)")
                    .accessibilityIdentifier("jump-\(title)")
                }
            }
            .padding(.horizontal, 16)
        }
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

    /// Body part and equipment, minus the one the section header already says.
    private func detail(_ e: Exercise) -> String {
        let both = "\(e.bodyPart.displayName) · \(e.category.displayName)"
        guard search.isEmpty else { return both }
        switch mode.wrappedValue {
        case .az: return both
        case .bodyPart: return e.category.displayName
        case .equipment: return e.bodyPart.displayName
        }
    }

    @ViewBuilder
    private func row(_ e: Exercise) -> some View {
        Group {
            if typeSize.isAccessibilitySize { stackedRow(e) } else { sideBySideRow(e) }
        }
        // The separator ends with the row, short of the letter strip.
        .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] }
    }

    /// Accessibility text sizes: the name gets the whole width, so no word breaks.
    private func stackedRow(_ e: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ExerciseThumb(exercise: e, identifier: Self.thumbIdentifier)
            Text(e.name).exerciseRowTitle()
            Text(detail(e)).exerciseRowSub()
            let n = counts[e.name] ?? 0
            if n > 0 { Text(HistoryFmt.plural(n, "time") + " performed").exerciseRowSub() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }

    private func sideBySideRow(_ e: Exercise) -> some View {
        HStack(spacing: 12) {
            ExerciseThumb(exercise: e, identifier: Self.thumbIdentifier)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).exerciseRowTitle()
                Text(detail(e)).exerciseRowSub()
            }
            // Separator starts under the name, not under the thumbnail.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer()
            let n = counts[e.name] ?? 0
            // Nothing for never performed: a column of dashes hid the numbers.
            if n > 0 {
                Text("\(n)").exerciseRowValue().accessibilityLabel(HistoryFmt.plural(n, "time") + " performed")
            }
        }
        .frame(minHeight: ExerciseListMetrics.rowHeight - 8) // + 4 above and below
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
        let new = await Task.detached(priority: .userInitiated) {
            HistoryStats.timesPerformed(in: ModelContext(container))
        }.value
        if new != counts { counts = new } // the same counts must not rebuild the list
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

/// Jump chip: a quiet grey pill with a down arrow, so it never reads as a filter menu (those are blue).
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
