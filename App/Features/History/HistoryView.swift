import GymCore
import SwiftData
import SwiftUI

/// Navigation target for a history workout.
struct WorkoutRoute: Hashable {
    let workout: Workout
    var editing = false
}

/// Navigation target for one gym day (from the calendar or the weeks view).
struct HistoryDayRoute: Hashable {
    let date: Date
}

/// List filter: one exercise or one body part.
enum HistoryFilter: Hashable {
    case exercise(String)
    case bodyPart(BodyPart)

    var label: String {
        switch self {
        case .exercise(let name): name
        case .bodyPart(let part): part.displayName
        }
    }
}

/// History tab: List (month sections, day headers, Strong-style cards, search, filter) / Calendar / Weeks.
/// Only dates are touched up front; card and header stats are computed lazily as rows scroll in.
struct HistoryView: View {
    enum Mode: String, CaseIterable { case list = "List", calendar = "Calendar", weeks = "Weeks" }

    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var liveWorkouts: [Workout]
    /// The list as it was when the workout sheet came up (pass 10). Under the sheet History is not visible, yet every
    /// set tick changes the store and re-ran this query (fetch of ~1,350 workouts, ~30 ms on the main thread in the
    /// simulator, right in the tick's first frames). Finished workouts cannot change while the sheet is up; the live
    /// query is read again as soon as it goes away.
    @State private var frozenWorkouts: [Workout]?
    private var workouts: [Workout] { frozenWorkouts ?? liveWorkouts }
    /// The workout sheet is up (active workout expanded, or the finish summary): same test as RootView's sheet.
    private var covered: Bool { (session.activeWorkout != nil && session.isExpanded) || session.presentedSummary != nil }
    @AppStorage("historyMode") private var mode: Mode = .list
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var matches: Set<PersistentIdentifier>?
    @State private var filter: HistoryFilter?
    @State private var filterMatches: Set<PersistentIdentifier>?
    @State private var usedExercises: [String] = []
    @State private var weeks: [WeekSummary] = []
    @State private var expandedWeeks: Set<Date> = []
    private let debugScreen: String?

    init(debugScreen: String? = nil) {
        self.debugScreen = debugScreen
        #if DEBUG
        if debugScreen == nil { HistoryDebug.presentIfRequested() }
        // UI tests launch with `-gymlogScreen start` and expect the List view, whatever an earlier test left.
        if HistoryDebug.current == "start" { UserDefaults.standard.set(Mode.list.rawValue, forKey: "historyMode") }
        #endif
    }

    struct Day: Identifiable {
        let date: Date
        let workouts: [Workout]
        var id: Date { date }
    }

    struct Month: Identifiable {
        let date: Date
        var days: [Day]
        var id: Date { date }
    }

    /// One linear pass over the (already newest-first) workouts.
    private var months: [Month] {
        let cal = Stats.calendar
        var result: [Month] = []
        var dayDate: Date?
        var dayWorkouts: [Workout] = []
        func flush() {
            guard let d = dayDate, !dayWorkouts.isEmpty else { return }
            let month = cal.dateInterval(of: .month, for: d)!.start
            if result.last?.date != month { result.append(Month(date: month, days: [])) }
            result[result.count - 1].days.append(Day(date: d, workouts: dayWorkouts))
        }
        for w in workouts {
            if let matches, !matches.contains(w.persistentModelID) { continue }
            if let filterMatches, !filterMatches.contains(w.persistentModelID) { continue }
            let d = cal.startOfDay(for: w.startedAt)
            if d != dayDate { flush(); dayDate = d; dayWorkouts = [] }
            dayWorkouts.append(w)
        }
        flush()
        return result
    }

    var body: some View {
        NavigationStack(path: $path) {
            // One fixed header above whichever view is showing: the picker never moves, whatever the mode or scroll
            // position. (It used to sit in each view's own top inset under a collapsing large title and a search
            // drawer that hid on scroll, so it jumped between three heights.)
            VStack(spacing: 0) {
                ScreenHeader(title: "History").padding(.horizontal, Theme.margin)
                modePicker
                if mode == .list {
                    searchField
                    filterRow.padding(.bottom, 6)
                }
                Group {
                    switch mode {
                    case .list: listView
                    case .calendar:
                        HistoryCalendarView(workouts: workouts) { day in
                            path.append(HistoryDayRoute(date: day))
                        }
                    case .weeks: weeksView
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: WorkoutRoute.self) { route in
                WorkoutDetailView(workout: route.workout, startEditing: route.editing)
            }
            .navigationDestination(for: HistoryDayRoute.self) { route in
                dayView(route.date)
            }
        }
        .onAppear(perform: applyDebugScreen)
        .onAppear { if covered { frozenWorkouts = liveWorkouts } }
        .onChange(of: covered) { _, now in frozenWorkouts = now ? liveWorkouts : nil }
        #if DEBUG
        .overlay(alignment: .topTrailing) { if FrameStats.enabled { FrameStatsOverlay().padding(.top, 2) } }
        .overlay(alignment: .topLeading) { FrameProbe(id: "history").padding(.top, 300) }
        #endif
    }

    // MARK: Header

    private var modePicker: some View {
        UnderlineTabs(selection: $mode, items: Mode.allCases.map { ($0, $0.rawValue) })
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("historyMode")
    }

    /// Always visible in List mode (it was a search drawer that only showed after pulling the list down).
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textDim)
            TextField("Workout or exercise", text: $search)
                .appFont(16)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("historySearch")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textDim).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 38)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 8)
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let filter {
                    Button { self.filter = nil } label: {
                        FilterChipLabel(text: filter.label, active: true, systemImage: "xmark")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Clear filter \(filter.label)")
                    .accessibilityIdentifier("clearHistoryFilter")
                }
                Menu {
                    ForEach(usedExercises, id: \.self) { name in Button(name) { filter = .exercise(name) } }
                } label: {
                    FilterChipLabel(text: "Exercise", active: false)
                }
                .accessibilityIdentifier("historyFilterExercise")
                Menu {
                    ForEach(BodyPart.allCases, id: \.self) { p in Button(p.displayName) { filter = .bodyPart(p) } }
                } label: {
                    FilterChipLabel(text: "Body Part", active: false)
                }
                .accessibilityIdentifier("historyFilterBodyPart")
            }
            .padding(.horizontal, Theme.margin)
        }
    }

    // MARK: List

    private var listView: some View {
        ScrollView {
            let months = months
            LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                if months.isEmpty { emptyState }
                ForEach(months) { month in
                    Section {
                        ForEach(month.days) { day in
                            DayHeader(workouts: day.workouts).id(day.date)
                            ForEach(day.workouts) { w in card(w) }
                        }
                    } header: {
                        Text(HistoryFmt.monthHeader(month.date))
                            .appFont(13, .semibold).tracking(0.3)
                            .foregroundStyle(Theme.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .background(Theme.bg)
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: search) {
            let q = search
            if q.trimmingCharacters(in: .whitespaces).isEmpty { matches = nil; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            matches = HistoryStats.workoutIDs(matching: q, in: context)
        }
        .task(id: filter) { filterMatches = filter.map(workoutIDs) }
        .task(id: workouts.count) { await loadUsedExercises() }
    }

    private func card(_ w: Workout) -> some View {
        ZStack(alignment: .topTrailing) {
            Button { path.append(WorkoutRoute(workout: w)) } label: { WorkoutCard(workout: w, underDayHeader: true) }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("historyCard")
            WorkoutMenu(workout: w) { path.append(WorkoutRoute(workout: w, editing: true)) }
                .padding(.top, 4)
                .padding(.trailing, 4)
        }
    }

    private var emptyState: some View {
        let narrowed = matches != nil || filterMatches != nil
        return VStack(spacing: 8) {
            Image(systemName: narrowed ? "magnifyingglass" : "clock")
                .font(.system(size: 32))
            Text(narrowed ? "No workouts match" : "No workouts yet")
                .appFont(16, .semibold)
            if narrowed {
                Text([search.trimmingCharacters(in: .whitespaces).isEmpty ? nil : "\"\(search)\"", filter?.label]
                    .compactMap { $0 }.joined(separator: " + "))
                    .appFont(14)
                if filter != nil {
                    Button("Clear filter") { filter = nil }
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                }
            } else {
                Text("Finished workouts show up here.").appFont(14)
            }
        }
        .foregroundStyle(Theme.textDim)
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    /// Finished workouts containing the filtered exercise, or any exercise of the filtered body part.
    private func workoutIDs(_ filter: HistoryFilter) -> Set<PersistentIdentifier> {
        let exercises: [Exercise]
        switch filter {
        case .exercise(let name):
            exercises = (try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == name }))) ?? []
        case .bodyPart(let part):
            let raw = part.rawValue
            exercises = (try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.bodyPartRaw == raw }))) ?? []
        }
        var ids = Set<PersistentIdentifier>()
        for exercise in exercises {
            for entry in exercise.workoutEntries {
                if let w = entry.workout, w.endedAt != nil { ids.insert(w.persistentModelID) }
            }
        }
        return ids
    }

    /// Exercises with history, most performed first (counted off the main thread).
    private func loadUsedExercises() async {
        let container = context.container
        let counts = await Task.detached(priority: .utility) { HistoryStats.timesPerformed(in: ModelContext(container)) }.value
        usedExercises = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    // MARK: Weeks

    private var weeksView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if workouts.isEmpty { emptyState }
                ForEach(weeks) { week in
                    HistoryWeekRow(week: week, expanded: expandedWeeks.contains(week.weekStart)) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if !expandedWeeks.insert(week.weekStart).inserted { expandedWeeks.remove(week.weekStart) }
                        }
                    }
                    if expandedWeeks.contains(week.weekStart) {
                        ForEach(days(in: week.weekStart)) { day in
                            Button { path.append(HistoryDayRoute(date: day.date)) } label: {
                                HStack {
                                    DayHeader(workouts: day.workouts, figures: false).padding(.top, -10)
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.textFaint)
                                }
                                .padding(.leading, 16)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("weekDay")
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
        }
        .task(id: workouts.count) {
            if let loaded = try? await HistoryWeeks.load(container: context.container, muscles: { MuscleDiagram.muscles($0) }) {
                weeks = loaded
            }
        }
    }

    /// Gym days of the week starting `weekStart`, oldest first (reads the already-loaded @Query list).
    private func days(in weekStart: Date) -> [Day] {
        let cal = Stats.calendar
        guard let end = cal.date(byAdding: .weekOfYear, value: 1, to: weekStart) else { return [] }
        let list = workouts.filter { $0.startedAt >= weekStart && $0.startedAt < end }
        return Dictionary(grouping: list) { cal.startOfDay(for: $0.startedAt) }
            .map { Day(date: $0.key, workouts: $0.value.sorted { $0.startedAt < $1.startedAt }) }
            .sorted { $0.date < $1.date }
    }

    // MARK: Day

    private func dayView(_ date: Date) -> some View {
        let cal = Stats.calendar
        let list = workouts.filter { cal.isDate($0.startedAt, inSameDayAs: date) }.sorted { $0.startedAt < $1.startedAt }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if list.isEmpty {
                    Text("No workouts on this day.").foregroundStyle(Theme.textDim).padding(.top, 40)
                } else {
                    DayHeader(workouts: list, figures: false)
                    WorkedDiagramCard(workouts: list, label: "Muscles worked that day", identifier: "dayMuscleDiagram")
                    ForEach(list) { w in card(w) }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
        }
        .background(Theme.bg)
        .navigationTitle(HistoryFmt.cardDate(date))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func applyDebugScreen() {
        #if DEBUG
        guard let debugScreen, path.isEmpty else { return }
        switch debugScreen {
        case "calendar": mode = .calendar
        case "historyWeeks", "historyWeeksOpen":
            mode = .weeks
            if debugScreen == "historyWeeksOpen", let w = workouts.first {
                expandedWeeks = [Stats.calendar.dateInterval(of: .weekOfYear, for: w.startedAt)!.start]
            }
        case "historyFiltered": mode = .list; filter = .bodyPart(.legs)
        case "historyNoMatch": mode = .list; filter = .bodyPart(.cardio)
        case "historyDay": if let w = workouts.first { path.append(HistoryDayRoute(date: Stats.calendar.startOfDay(for: w.startedAt))) }
        case "history": mode = .list
        case "historyDetail", "historyEdit":
            mode = .list
            // Newest workout with notes, else the newest workout.
            let w = workouts.first { !$0.notes.isEmpty } ?? workouts.first
            if let w { path.append(WorkoutRoute(workout: w, editing: debugScreen == "historyEdit")) }
        default: break
        }
        #endif
    }
}

/// Weeks view row: "Dec 7 – 13", gym days / workouts / sets / volume, and a Mon-Sun dot strip. Tap to expand.
private struct HistoryWeekRow: View {
    let week: WeekSummary
    let expanded: Bool
    var toggle: () -> Void

    var body: some View {
        let t = week.totals
        Button(action: toggle) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(HistoryFmt.weekRange(week.weekStart)).appFont(17, .semibold).foregroundStyle(Theme.text)
                        Spacer(minLength: 4)
                        if t.workouts > 0 {
                            Image(systemName: "chevron.down")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.textDim)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                    }
                    Text(t.workouts == 0 ? "No workouts"
                         : "\(HistoryFmt.plural(t.gymDays, "day")) · \(HistoryFmt.plural(t.workouts, "workout")) · \(HistoryFmt.plural(t.sets, "set")) · \(Fmt.weight(t.volume)) lb")
                        .appFont(13, mono: true)
                        .foregroundStyle(Theme.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    DotStrip(days: week.trainedDays)
                }
                if t.workouts > 0 {
                    // Same tiers as Profile's "This week so far".
                    MuscleDiagram(fills: MuscleDiagram.tierFills(week.muscleScores), spacing: 4)
                        .frame(width: 80, height: 72)
                        .accessibilityElement()
                        .accessibilityLabel("Muscles that week: \(MuscleDiagram.spoken(scores: week.muscleScores))")
                }
            }
            .frame(minHeight: 44)
            .cardStyle(padding: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(t.workouts == 0)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("historyWeek")
        .accessibilityValue(expanded ? "Expanded" : "")
    }
}

/// Seven dots, Monday first: filled = trained that day.
private struct DotStrip: View {
    let days: [Bool]
    private static let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Circle()
                    .fill(days[i] ? Theme.accent : Theme.field)
                    .frame(width: 8, height: 8)
            }
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(days.contains(true)
            ? "Trained " + Self.names.indices.filter { days[$0] }.map { Self.names[$0] }.joined(separator: ", ")
            : "")
    }
}
