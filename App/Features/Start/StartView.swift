import GymCore
import SwiftData
import SwiftUI
import UserNotifications

/// Home screen: Quick Start, the "Today" strip and the template grid. Starting a template is one tap.
struct StartView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Query private var templates: [WorkoutTemplate]
    @Query private var today: [Workout]
    /// Paused workouts (`WorkoutPause`), most recently paused first.
    @Query private var paused: [Workout]
    @AppStorage(AppSettings.Key.oneTapStart, store: GymStore.sharedDefaults) private var oneTapStart = true
    @AppStorage(TemplateOrder.sortKey) private var sortRaw = TemplateOrder.Sort.recent.rawValue
    @AppStorage(TemplateOrder.groupingKey) private var groupingRaw = TemplateOrder.Grouping.bodyPart.rawValue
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
    /// The first start, before iOS asks about notifications: one line on what they are for.
    @State private var explainingAlerts: PendingStart?
    @State private var alertsUndecided = false
    @AppStorage(StartView.alertsExplainedKey) private var alertsExplained = false

    static let collapsedKey = "templateCollapsedGroups"
    static let alertsExplainedKey = "restAlertsExplained"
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
            UserDefaults.standard.set(TemplateOrder.Grouping.bodyPart.rawValue, forKey: TemplateOrder.groupingKey)
            UserDefaults.standard.set("", forKey: Self.collapsedKey)
            UserDefaults.standard.set(TemplateOrder.Sort.recent.rawValue, forKey: TemplateOrder.sortKey)
        }
        #endif
    }

    private var grouping: TemplateOrder.Grouping { TemplateOrder.Grouping(rawValue: groupingRaw) ?? .bodyPart }

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    private func toggle(_ part: BodyPart) {
        var set = collapsed
        if set.contains(part.rawValue) { set.remove(part.rawValue) } else { set.insert(part.rawValue) }
        withAnimation(.snappy(duration: 0.25)) { collapsedRaw = set.sorted().joined(separator: ",") }
    }

    /// Body-part sections of the current sort order.
    private var groups: [BodyPartGrouping.Group<WorkoutTemplate>] { TemplateOrder.groups(shown) }

    private var sorted: [WorkoutTemplate] {
        TemplateOrder.sort(templates, by: TemplateOrder.Sort(rawValue: sortRaw) ?? .recent, today: today)
    }

    private var shown: [WorkoutTemplate] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return sorted }
        return sorted.filter { t in
            t.name.localizedCaseInsensitiveContains(q)
                || t.exercises.contains { $0.exercise?.name.localizedCaseInsensitiveContains(q) == true }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if searching { searchField }
                    if searching {
                        Overline("Results (\(shown.count))")
                    } else {
                        NotTrainedLine()
                        // Quiet: he starts nearly every workout from a template.
                        Button { requestStart(nil) } label: {
                            // The largest text sizes: two lines without the icon, not a three-line blob.
                            ViewThatFits(in: .horizontal) {
                                Label("Start an Empty Workout", systemImage: "play.circle").lineLimit(1)
                                Text("Start an Empty\nWorkout").multilineTextAlignment(.center).padding(.vertical, 8)
                            }
                        }
                        .buttonStyle(.primary(.tint))
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        .accessibilityLabel("Start an Empty Workout")
                        .accessibilityIdentifier("startEmpty")
                        if !paused.isEmpty { pausedSection }
                        if !today.isEmpty { todayStrip }
                        templatesHeader
                    }
                    if templates.isEmpty && !searching {
                        emptyTemplates
                    } else if shown.isEmpty {
                        Text(templates.isEmpty ? "No templates yet." : "No templates match \"\(search)\".")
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
            .pinnedTopBar("Start Workout") {
                TopBarButton(symbol: searching ? "xmark" : "magnifyingglass",
                             label: searching ? "Close search" : "Search templates") {
                    withAnimation {
                        searching.toggle()
                        if !searching { search = "" }
                    }
                    searchFocused = searching
                }
                TopBarButton(symbol: "plus", scale: 1.1, label: "New template") { editing = EditorTarget(template: nil) }
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
        }
        #if DEBUG
        .onAppear {
            // `-gymlogScreen templatePreview [-gymlogTemplate "<name>"]`: opens that template's preview sheet.
            guard WorkoutDebug.screen == "templatePreview", preview == nil else { return }
            let name = UserDefaults.standard.string(forKey: "gymlogTemplate") ?? "Tricep Machine"
            preview = templates.first { $0.name == name } ?? templates.first
        }
        #endif
        .task { alertsUndecided = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined }
        .appPrompt(isPresented: Binding(get: { explainingAlerts != nil }, set: { if !$0 { explainingAlerts = nil } }),
                   explainingAlerts.map { pending in AppPrompt(
                       title: "Rest timer alerts",
                       message: "GymLog can tell you when your rest is over, even with the phone locked. iOS asks next.",
                       actions: [.init(title: "Continue", identifier: "alertsContinue") {
                                     alertsExplained = true
                                     requestStart(pending.template)
                                 },
                                 .init(title: "Cancel", role: .cancel)]) })
        // The watch lists the templates in this order.
        .onChange(of: [sortRaw, groupingRaw]) { PhoneWatchBridge.shared.push() }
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
        .appPrompt(isPresented: Binding(get: { finishingPaused != nil }, set: { if !$0 { finishingPaused = nil } }),
                   finishingPaused.map { workout in .finishWorkout { session.finish(workout, discardUnfinished: $0) } })
        .appPrompt(isPresented: Binding(get: { discardingPaused != nil }, set: { if !$0 { discardingPaused = nil } }),
                   discardingPaused.map { workout in AppPrompt(
                       title: "Discard Workout?",
                       message: "\(workout.name) and its \(WorkoutPause.setsText(workout)) will be deleted.",
                       actions: [.init(title: "Discard Workout", role: .destructive) { session.discardPaused(workout) },
                                 .init(title: "Keep Workout", role: .cancel)]) })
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
                Overline(part.displayName, color: Theme.text)
                Overline("\(count)")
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
            Overline("Paused")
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
        SearchField(prompt: "Search templates", text: $search, focused: $searchFocused)
    }

    private var todayStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Today")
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
            Text("Templates").sectionTitle()
            Text("\(templates.count)").appFont(17, .medium, mono: true)
                .foregroundStyle(Theme.textDim)
                .accessibilityLabel(HistoryFmt.plural(templates.count, "template"))
        }
        // Accessibility text sizes: the buttons get their own line so "Templates" never breaks mid-word.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                title
                templateMenu
            }
            .padding(.top, 10)
        } else {
            HStack(spacing: 8) {
                title
                Spacer()
                templateMenu.padding(.trailing, -5)
            }
            .padding(.top, 10)
        }
    }

    /// One heading row: "Templates 21" and one "..." menu with every list option (one-tap start,
    /// grouping, sort order).
    private var templateMenu: some View {
        Menu {
            Toggle("Start with One Tap", isOn: $oneTapStart)
            Section("Show") {
                Picker("Show", selection: $groupingRaw) {
                    ForEach(TemplateOrder.Grouping.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
            Section("Sort By") {
                Picker("Sort By", selection: $sortRaw) {
                    ForEach(TemplateOrder.Sort.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.inline)
            }
        } label: { ChipLabel().frame(width: 44, height: 44).contentShape(Rectangle()) }
        .accessibilityLabel("Template options")
    }

    // MARK: Starting

    private func isDoneToday(_ template: WorkoutTemplate) -> Bool {
        TemplateOrder.isDone(template, TemplateOrder.doneToday(today))
    }

    private func tap(_ template: WorkoutTemplate) {
        if oneTapStart { requestStart(template) } else { preview = template }
    }

    /// nil template = empty workout.
    private func requestStart(_ template: WorkoutTemplate?) {
        if alertsUndecided && !alertsExplained && !Self.skipsAlertsExplainer {
            explainingAlerts = PendingStart(template: template)
            return
        }
        if session.activeWorkout != nil { pendingStart = PendingStart(template: template) } else { start(template) }
    }

    private func start(_ template: WorkoutTemplate?) {
        if let template { session.start(template: template) } else { session.startEmpty() }
    }

    /// UI tests get quiet notifications without a prompt (`-gymlogProvisionalNotifications`): nothing to explain.
    private static var skipsAlertsExplainer: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "gymlogProvisionalNotifications")
        #else
        return false
        #endif
    }

    // MARK: Empty state

    /// No templates yet: make one, or add a starter in one tap.
    private var emptyTemplates: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A template is a list of exercises you do together. Start it with one tap, with last time's numbers filled in.")
                .appFont(15).foregroundStyle(Theme.textDim)
            Button { editing = EditorTarget(template: nil) } label: {
                Label("Create template", systemImage: "plus")
            }
            .buttonStyle(.primary(.accent))
            .accessibilityIdentifier("createTemplate")
            Overline("Or add a starter").padding(.top, 8)
            ForEach(StarterTemplates.all) { starter in
                Button { addStarter(starter) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(starter.name).appFont(16, .semibold).foregroundStyle(Theme.text)
                            Text(starter.exercises.joined(separator: ", "))
                                .appFont(13).foregroundStyle(Theme.textDim)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 26)).foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                    }
                    .cardStyle()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Add \(starter.name) template")
                .accessibilityHint(starter.exercises.joined(separator: ", "))
                .accessibilityIdentifier("starter-\(starter.name)")
            }
        }
        .padding(.top, 4)
    }

    private func addStarter(_ starter: StarterTemplates.Starter) {
        do {
            try withAnimation { _ = try StarterTemplates.add(starter, rest: session.settings.defaultRest, into: context) }
        } catch {
            _ = context.saveOrReport() // says the save failed
        }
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
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isDoneToday {
                    Label("Done today", systemImage: "checkmark.circle.fill")
                        .labelStyle(TintedIconLabelStyle())
                        .appFont(12, .semibold)
                        .foregroundStyle(Theme.good)
                } else {
                    Text(template.lastPerformedAt.map { Fmt.relative($0) } ?? "Never")
                        .appFont(12, .medium)
                        .foregroundStyle(Theme.textDim)
                }
            }
            // Height follows the content; cards in one row match the taller one so the "last done" lines align.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardStyle(padding: 16)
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
            .padding(.top, 6).padding(.trailing, 4)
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
                                        .rowTitle()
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
                ToolbarItem(placement: .topBarLeading) { Button("Edit", action: onEdit).tint(Theme.text) }
                SheetCloseItem { dismiss() }
            }
            .sheet(item: $howTo) { ExerciseAboutSheet(exercise: $0) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }
}
