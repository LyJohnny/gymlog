import GymCore
import SwiftData
import SwiftUI

/// Home screen: Quick Start, the "Today" strip and the template grid. Starting a template is one tap.
struct StartView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Query private var templates: [WorkoutTemplate]
    @Query private var today: [Workout]
    /// Paused workouts (`WorkoutPause`), most recently paused first.
    @Query private var paused: [Workout]
    @AppStorage(AppSettings.Key.oneTapStart, store: GymStore.sharedDefaults) private var oneTapStart = true
    @AppStorage("templateSortV2") private var sortRaw = TemplateSort.recent.rawValue
    @AppStorage(StartView.groupingKey) private var groupingRaw = TemplateGrouping.bodyPart.rawValue
    /// Collapsed body-part groups, comma-separated `BodyPart` raw values.
    @AppStorage(StartView.collapsedKey) private var collapsedRaw = ""

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var searching = false
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var preview: WorkoutTemplate?
    @State private var editing: EditorTarget?
    @State private var renaming: WorkoutTemplate?
    @State private var renameDraft = ""
    @State private var deleting: WorkoutTemplate?
    @State private var pendingStart: PendingStart?
    /// "Finish It and Start New" finished a workout whose template would change: ask before starting the next one.
    @State private var pendingUpdate: PendingUpdate?
    /// Resume tapped while another workout is active: pause or finish that one first.
    @State private var pendingResume: Workout?
    /// Finish of a paused workout with unchecked sets: complete or discard them.
    @State private var finishingPaused: Workout?
    @State private var discardingPaused: Workout?

    enum TemplateSort: String, CaseIterable {
        case recent, custom, name, lastPerformed
        var title: String {
            switch self {
            case .recent: "Recent (Done Today Last)"
            case .custom: "Default Order"
            case .name: "Name"
            case .lastPerformed: "Last Performed"
            }
        }
    }

    /// "By Body Part" sections (default) or the flat grid ("One List"; raw value kept so saved choices survive).
    enum TemplateGrouping: String, CaseIterable {
        case bodyPart, recent
        var title: String { self == .bodyPart ? "By Body Part" : "One List" }
    }

    static let groupingKey = "templateGrouping"
    static let collapsedKey = "templateCollapsedGroups"
    #if DEBUG
    private static var didResetForTests = false
    #endif

    struct EditorTarget: Identifiable {
        let id = UUID()
        let template: WorkoutTemplate?
    }

    /// A start that is waiting on "a workout is already active".
    struct PendingUpdate: Identifiable {
        let id = UUID()
        let finished: Workout
        let next: WorkoutTemplate?
        /// Resume this paused workout instead of starting `next`.
        var resume: Workout?
    }

    struct PendingStart: Identifiable {
        let id = UUID()
        let template: WorkoutTemplate?
    }

    init() {
        let start = Calendar.current.startOfDay(for: Date())
        // Ended today (a workout paused days ago and finished today counts today).
        _today = Query(filter: WorkoutPause.finished(endedSince: start), sort: \Workout.startedAt)
        _paused = Query(filter: #Predicate<Workout> { $0.endedAt == nil && $0.pausedAt != nil },
                        sort: \Workout.pausedAt, order: .reverse)
        #if DEBUG
        // UI tests launch with `-gymlogScreen start` and expect every group open in body-part mode (default sort), whatever an
        // earlier test left. Once per launch: StartView is re-created on every parent update.
        if WorkoutDebug.screen == "start", !Self.didResetForTests {
            Self.didResetForTests = true
            UserDefaults.standard.set(TemplateGrouping.bodyPart.rawValue, forKey: Self.groupingKey)
            UserDefaults.standard.set("", forKey: Self.collapsedKey)
            UserDefaults.standard.set(TemplateSort.recent.rawValue, forKey: "templateSortV2")
        }
        #endif
    }

    private var grouping: TemplateGrouping { TemplateGrouping(rawValue: groupingRaw) ?? .bodyPart }

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    private func toggle(_ part: BodyPart) {
        var set = collapsed
        if set.contains(part.rawValue) { set.remove(part.rawValue) } else { set.insert(part.rawValue) }
        withAnimation(.snappy(duration: 0.25)) { collapsedRaw = set.sorted().joined(separator: ",") }
    }

    /// Body-part sections of the current sort order (group = first exercise's body part, `BodyPartGrouping`).
    private var groups: [BodyPartGrouping.Group<WorkoutTemplate>] {
        BodyPartGrouping.templates(shown) { $0.sortedExercises.first?.exercise?.bodyPart }
    }

    private var sorted: [WorkoutTemplate] {
        let byRecent = templates.sorted { ($0.lastPerformedAt ?? .distantPast) > ($1.lastPerformedAt ?? .distantPast) }
        switch TemplateSort(rawValue: sortRaw) ?? .recent {
        case .recent:
            // Most recently performed first; what he already did today moves to the end (keeps its green check).
            let done = doneToday
            let isDone = { (t: WorkoutTemplate) in done.contains(t.id.uuidString) || done.contains(t.name.lowercased()) }
            return byRecent.filter { !isDone($0) } + byRecent.filter(isDone)
        case .custom: return templates.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        case .name: return templates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastPerformed: return byRecent
        }
    }

    private var shown: [WorkoutTemplate] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return sorted }
        return sorted.filter { t in
            t.name.localizedCaseInsensitiveContains(q)
                || t.exercises.contains { $0.exercise?.name.localizedCaseInsensitiveContains(q) == true }
        }
    }

    private var doneToday: Set<String> {
        Set(today.flatMap { [$0.templateID?.uuidString, $0.name.lowercased()].compactMap { $0 } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if searching { searchField }
                    if searching {
                        Text("Results (\(shown.count))").appFont(17, .semibold)
                    } else {
                        Button("Start an Empty Workout") { requestStart(nil) }
                            .buttonStyle(.primary)
                            .padding(.top, 6)
                            .accessibilityIdentifier("startEmpty")
                        if !paused.isEmpty { pausedSection }
                        if !today.isEmpty { todayStrip }
                        templatesHeader
                    }
                    if shown.isEmpty {
                        Text(templates.isEmpty ? "No templates yet. Tap + Template to make one." : "No templates match \"\(search)\".")
                            .foregroundStyle(Theme.textDim)
                            .padding(.vertical, 20)
                    }
                    if grouping == .bodyPart && !searching {
                        ForEach(groups, id: \.bodyPart) { group in
                            let isCollapsed = collapsed.contains(group.bodyPart.rawValue)
                            groupHeader(group.bodyPart, count: group.items.count, collapsed: isCollapsed)
                            if !isCollapsed { groupGrid(group.items).padding(.bottom, 6) }
                        }
                    } else {
                        grid(shown)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.bg)
            .navigationTitle("Start Workout")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation {
                            searching.toggle()
                            if !searching { search = "" }
                        }
                        searchFocused = searching
                    } label: {
                        Image(systemName: searching ? "xmark" : "magnifyingglass")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(searching ? "Close search" : "Search templates")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        #if DEBUG
        .onAppear {
            // `-gymlogScreen templatePreview [-gymlogTemplate "<name>"]`: opens that template's preview sheet.
            guard WorkoutDebug.screen == "templatePreview", preview == nil else { return }
            let name = UserDefaults.standard.string(forKey: "gymlogTemplate") ?? "Tricep Machine"
            preview = templates.first { $0.name == name } ?? templates.first
        }
        #endif
        .sheet(item: $preview) { template in
            TemplatePreviewSheet(template: template, onStart: { preview = nil; requestStart(template) },
                                 onEdit: { preview = nil; editing = EditorTarget(template: template) })
        }
        .sheet(item: $editing) { target in TemplateEditorView(template: target.template) }
        // `presenting:` hands the template to the buttons: the binding clears `renaming` before a button's action runs.
        .alert("Rename template", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { template in
            TextField("Name", text: $renameDraft)
            Button("Save") { TemplateActions.rename(template, to: renameDraft, in: context) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { template in
            Button("Delete Template", role: .destructive) { TemplateActions.delete(template, in: context) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your past workouts stay in History.")
        }
        .confirmationDialog("A workout is already in progress", isPresented: Binding(get: { pendingStart != nil }, set: { if !$0 { pendingStart = nil } }),
                            titleVisibility: .visible, presenting: pendingStart) { pending in
            Button("Pause It and Start New") { session.pause(); start(pending.template) }
            Button("Resume \(session.activeWorkout?.name ?? "Current Workout")") { session.isExpanded = true }
            Button("Finish It and Start New") { finishCurrent(next: pending.template, resume: nil) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Paused workouts wait here until you come back. Finishing discards unfinished sets.")
        }
        .confirmationDialog("Resume \(pendingResume?.name ?? "workout")?", isPresented: Binding(get: { pendingResume != nil }, set: { if !$0 { pendingResume = nil } }),
                            titleVisibility: .visible, presenting: pendingResume) { workout in
            Button("Pause Current and Resume") { session.pause(); session.resume(workout) }
            Button("Finish Current and Resume") { finishCurrent(next: nil, resume: workout) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("\(session.activeWorkout?.name ?? "Another workout") is in progress. Finishing it discards its unfinished sets.")
        }
        .confirmationDialog("Finish workout?", isPresented: Binding(get: { finishingPaused != nil }, set: { if !$0 { finishingPaused = nil } }),
                            titleVisibility: .visible, presenting: finishingPaused) { workout in
            Button("Complete Unfinished Sets") { session.finish(workout, discardUnfinished: false) }
            Button("Discard Unfinished Sets", role: .destructive) { session.finish(workout, discardUnfinished: true) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Unfinished sets will be discarded unless you complete them.")
        }
        .confirmationDialog("Discard this workout?", isPresented: Binding(get: { discardingPaused != nil }, set: { if !$0 { discardingPaused = nil } }),
                            titleVisibility: .visible, presenting: discardingPaused) { workout in
            Button("Discard Workout", role: .destructive) { session.discardPaused(workout) }
            Button("Cancel", role: .cancel) {}
        } message: { workout in
            Text("\(workout.name) and its \(WorkoutPause.setsText(workout)) will be deleted.")
        }
        .alert("Update Template", isPresented: Binding(get: { pendingUpdate != nil }, set: { if !$0 { pendingUpdate = nil } }),
               presenting: pendingUpdate) { update in
            Button("Update Values") { session.updateTemplateFromWorkout(update.finished); proceed(update) }
            Button("Keep Original", role: .cancel) { proceed(update) }
        } message: { _ in
            Text("You've made changes from your original template. Would you like to update it?")
        }
    }

    /// Two columns; one at accessibility text sizes (names and exercises wrap instead of truncating).
    private var columnCount: Int { typeSize.isAccessibilitySize ? 1 : 2 }

    private func grid(_ items: [WorkoutTemplate]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columnCount), spacing: 14) {
            ForEach(items) { card($0) }
        }
    }

    /// Same 2-column layout, not lazy: several lazy grids in one stack left later cards out of the accessibility
    /// tree (UI tests could not find a visible card). 21 cards is cheap.
    private func groupGrid(_ items: [WorkoutTemplate]) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 14) {
            ForEach(Array(stride(from: 0, to: items.count, by: columnCount)), id: \.self) { i in
                GridRow {
                    card(items[i])
                    if columnCount == 2 {
                        if i + 1 < items.count { card(items[i + 1]) } else { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                    }
                }
            }
        }
    }

    private func card(_ template: WorkoutTemplate) -> some View {
        TemplateCard(template: template, isDoneToday: isDoneToday(template),
                     onTap: { tap(template) },
                     onPreview: { preview = template },
                     onEdit: { editing = EditorTarget(template: template) },
                     onRename: { renameDraft = template.name; renaming = template },
                     onDuplicate: { TemplateActions.duplicate(template, in: context) },
                     onDelete: { deleting = template })
    }

    /// "Legs  6  ⌄": tap to collapse/expand (remembered across launches).
    private func groupHeader(_ part: BodyPart, count: Int, collapsed: Bool) -> some View {
        Button { toggle(part) } label: {
            HStack(spacing: 8) {
                Text(part.displayName).appFont(15, .semibold).foregroundStyle(Theme.text)
                Text("\(count)").appFont(15, .medium, mono: true).foregroundStyle(Theme.textDim)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textDim)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .accessibilityLabel("\(part.displayName), \(HistoryFmt.plural(count, "template")), \(collapsed ? "collapsed" : "expanded")")
        .accessibilityHint(collapsed ? "Shows these templates" : "Hides these templates")
        .accessibilityIdentifier("group-\(part.displayName)")
    }

    private var pausedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Paused").appFont(17, .semibold)
            ForEach(paused) { workout in
                PausedWorkoutCard(workout: workout,
                                  onResume: { requestResume(workout) },
                                  onFinish: { finishPaused(workout) },
                                  onDiscard: { discardingPaused = workout })
            }
        }
        .padding(.top, 4)
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textDim)
            TextField("Search templates", text: $search)
                .focused($searchFocused)
                .submitLabel(.search)
        }
        .insetField()
    }

    private var todayStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Today").appFont(17, .semibold)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(todayChips, id: \.self) { text in
                        Label(text, systemImage: "checkmark.circle.fill")
                            .appFont(13, .semibold)
                            .foregroundStyle(Theme.text)
                            .labelStyle(TintedIconLabelStyle())
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.goodRow, in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder private var templatesHeader: some View {
        let title = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Templates").appFont(26, .bold)
                .accessibilityAddTraits(.isHeader)
            Text("\(templates.count)").appFont(17, .medium, mono: true)
                .foregroundStyle(Theme.textDim)
                .accessibilityLabel(HistoryFmt.plural(templates.count, "template"))
        }
        // Accessibility text sizes: the buttons get their own line so "Templates" never breaks mid-word.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                title
                HStack(spacing: 8) { newTemplateButton; templateMenu }
            }
            .padding(.top, 10)
        } else {
            HStack(spacing: 8) {
                title
                Spacer()
                newTemplateButton
                templateMenu.padding(.trailing, -5)
            }
            .padding(.top, 10)
        }
    }

    private var newTemplateButton: some View {
        Button { editing = EditorTarget(template: nil) } label: {
            HStack(spacing: 3) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                Text("Template").appFont(15, .medium)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 10).frame(minHeight: 30)
            .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("New template")
    }

    /// One heading row: "Templates 21", "+ Template", and one "..." menu with every list option (one-tap start,
    /// grouping, sort order).
    private var templateMenu: some View {
        Menu {
            Toggle("Start with One Tap", isOn: $oneTapStart)
            Section("Show") {
                Picker("Show", selection: $groupingRaw) {
                    ForEach(TemplateGrouping.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
            Section("Sort By") {
                Picker("Sort By", selection: $sortRaw) {
                    ForEach(TemplateSort.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
        } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
        .accessibilityLabel("Template options")
    }

    // MARK: Starting

    private func isDoneToday(_ template: WorkoutTemplate) -> Bool {
        doneToday.contains(template.id.uuidString) || doneToday.contains(template.name.lowercased())
    }

    private func tap(_ template: WorkoutTemplate) {
        if oneTapStart { requestStart(template) } else { preview = template }
    }

    /// nil template = empty workout.
    private func requestStart(_ template: WorkoutTemplate?) {
        if session.activeWorkout != nil { pendingStart = PendingStart(template: template) } else { start(template) }
    }

    private func start(_ template: WorkoutTemplate?) {
        if let template { session.start(template: template) } else { session.startEmpty() }
    }

    // MARK: Paused workouts

    private func requestResume(_ workout: Workout) {
        if session.activeWorkout != nil { pendingResume = workout } else { session.resume(workout) }
    }

    /// Same finish path as the workout sheet (summary, PRs, template merge); asks about unchecked sets first.
    private func finishPaused(_ workout: Workout) {
        if workout.entries.contains(where: { $0.sets.contains { !$0.isCompleted } }) {
            finishingPaused = workout
        } else {
            session.finish(workout, discardUnfinished: false)
        }
    }

    /// "Finish It and Start New" / "Finish Current and Resume": finishes the active workout (unfinished sets
    /// discarded), asks about the template if it would change, then starts `next` or resumes `resume`.
    private func finishCurrent(next: WorkoutTemplate?, resume: Workout?) {
        let summary = session.finish(discardUnfinished: true, present: false)
        if let summary, summary.wouldUpdateTemplate, !summary.templateUpdated {
            // Same prompt as the finish summary, answered before the next workout starts.
            pendingUpdate = PendingUpdate(finished: summary.workout, next: next, resume: resume)
        } else if let resume {
            session.resume(resume)
        } else {
            start(next)
        }
    }

    private func proceed(_ update: PendingUpdate) {
        if let resume = update.resume { session.resume(resume) } else { start(update.next) }
    }

    /// "Chest Press 4 sets" per exercise done today (repeats of the same exercise are summed), in order done.
    private var todayChips: [String] {
        var order: [String] = []
        var sets: [String: Int] = [:]
        for workout in today {
            for entry in workout.sortedEntries {
                let name = entry.exercise?.name.components(separatedBy: " (").first ?? workout.name
                if sets[name] == nil { order.append(name) }
                sets[name, default: 0] += entry.sets.count
            }
        }
        return order.map { "\($0) \(sets[$0]!) set\(sets[$0] == 1 ? "" : "s")" }
    }
}

private struct TintedIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(Theme.good)
            configuration.title
        }
    }
}

/// Template grid card: name, exercise list, last performed, "..." menu, green check when done today.
struct TemplateCard: View {
    let template: WorkoutTemplate
    let isDoneToday: Bool
    let onTap: () -> Void
    let onPreview: () -> Void
    let onEdit: () -> Void
    let onRename: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                Text(template.name)
                    .appFont(16, .semibold)
                    .foregroundStyle(Theme.text)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .padding(.trailing, 36)
                Text(template.sortedExercises.compactMap { $0.exercise?.name }.joined(separator: ", "))
                    .appFont(13)
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Image(systemName: isDoneToday ? "checkmark.circle.fill" : "clock.fill")
                        .appFont(12)
                        .foregroundStyle(isDoneToday ? Theme.good : Theme.textDim)
                    Text(template.lastPerformedAt.map { Fmt.relative($0) } ?? "Never")
                        .foregroundStyle(Theme.textDim)
                }
                .appFont(13)
            }
            // Height follows the content; cards in one row match the taller one so the "last done" lines align.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardStyle(padding: 14)
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(template.name)\(isDoneToday ? ", done today" : "")")
        .accessibilityHint("Starts the workout")
        .accessibilityIdentifier("template-\(template.name)")
        .overlay(alignment: .topTrailing) {
            Menu {
                Button("Preview", systemImage: "eye", action: onPreview)
                Button("Edit Template", systemImage: "pencil", action: onEdit)
                Button("Rename", systemImage: "character.cursor.ibeam", action: onRename)
                Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
                Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
            } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
            .padding(.top, 5).padding(.trailing, 6)
            .accessibilityLabel("Options for \(template.name)")
            .accessibilityIdentifier("templateMenu-\(template.name)")
        }
    }
}

/// Tap-a-card preview (when one-tap start is off, or from the card menu): exercises, last performed, Start.
struct TemplatePreviewSheet: View {
    let template: WorkoutTemplate
    let onStart: () -> Void
    let onEdit: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var howTo: Exercise?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if let last = template.lastPerformedAt {
                    Label("Last performed \(Fmt.relative(last).lowercased())", systemImage: "clock")
                        .appFont(14).foregroundStyle(Theme.textDim)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(template.sortedExercises) { te in
                            HStack(spacing: 12) {
                                ExerciseThumb(exercise: te.exercise, size: 44, identifier: "previewThumb")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(te.sets.count) × \(te.exercise?.name ?? "Exercise")")
                                        .appFont(16, .semibold)
                                    // Non-breaking spaces inside each set: a line never ends between "75 lb" and "× 10".
                                    Text(te.sortedSets.map { Fmt.set(weight: $0.weight, reps: $0.reps).timesSign
                                        .replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: ", "))
                                        .appFont(13, mono: true).foregroundStyle(Theme.textDim)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if let exercise = te.exercise {
                                    HowToButton { howTo = exercise }
                                        .accessibilityLabel("How to do \(exercise.name)")
                                }
                            }
                        }
                    }
                }
                Button("Start Workout", action: onStart).buttonStyle(.primary)
            }
            .padding(16)
            .background(Theme.bg)
            .navigationTitle(template.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .primaryAction) { Button("Edit", action: onEdit) }
            }
            .sheet(item: $howTo) { ExerciseAboutSheet(exercise: $0) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }
}
