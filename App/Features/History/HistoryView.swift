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
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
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
            Group {
                switch mode {
                case .list: listView
                case .calendar:
                    HistoryCalendarView(workouts: workouts, header: AnyView(modePicker)) { day in
                        path.append(HistoryDayRoute(date: day))
                    }
                case .weeks: weeksView
                }
            }
            .background(Theme.bg)
            .navigationTitle("History")
            .navigationDestination(for: WorkoutRoute.self) { route in
                WorkoutDetailView(workout: route.workout, startEditing: route.editing)
            }
            .navigationDestination(for: HistoryDayRoute.self) { route in
                dayView(route.date)
            }
        }
        .onAppear(perform: applyDebugScreen)
    }

    // MARK: Header

    private var modePicker: some View {
        Picker("View", selection: $mode) {
            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .accessibilityIdentifier("historyMode")
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let filter {
                    Button { self.filter = nil } label: {
                        FilterChipLabel(text: filter.label, active: true, systemImage: "xmark")
                    }
                    .buttonStyle(.plain)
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
            .padding(.horizontal, 20)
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
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textDim.opacity(0.8))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .background(Theme.bg)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                modePicker
                filterRow
            }
            .background(Theme.bg, ignoresSafeAreaEdges: [])
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Workout or exercise")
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
            Button { path.append(WorkoutRoute(workout: w)) } label: { WorkoutCard(workout: w) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("historyCard")
            WorkoutMenu(workout: w) { path.append(WorkoutRoute(workout: w, editing: true)) }
                .padding(.top, 2)
                .padding(.trailing, 2)
        }
    }

    private var emptyState: some View {
        let narrowed = matches != nil || filterMatches != nil
        return VStack(spacing: 8) {
            Image(systemName: narrowed ? "magnifyingglass" : "clock")
                .font(.system(size: 32))
            Text(narrowed ? "No workouts match" : "No workouts yet")
                .font(.system(size: 16, weight: .semibold))
            if narrowed {
                Text([search.trimmingCharacters(in: .whitespaces).isEmpty ? nil : "\"\(search)\"", filter?.label]
                    .compactMap { $0 }.joined(separator: " + "))
                    .font(.system(size: 14))
                if filter != nil {
                    Button("Clear filter") { filter = nil }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                }
            } else {
                Text("Finished workouts show up here.").font(.system(size: 14))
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
                                    DayHeader(workouts: day.workouts).padding(.top, -10)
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
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .top, spacing: 0) { modePicker.background(Theme.bg, ignoresSafeAreaEdges: []) }
        .task(id: workouts.count) {
            if let loaded = try? await HistoryWeeks.load(container: context.container) { weeks = loaded }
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
                    DayHeader(workouts: list)
                    ForEach(list) { w in card(w) }
                }
            }
            .padding(.horizontal, 20)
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
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(HistoryFmt.weekRange(week.weekStart)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                    Spacer()
                    DotStrip(days: week.trainedDays)
                    if t.workouts > 0 {
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(Theme.textDim)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
                Text(t.workouts == 0 ? "No workouts"
                     : "\(HistoryFmt.plural(t.gymDays, "day")) · \(HistoryFmt.plural(t.workouts, "workout")) · \(HistoryFmt.plural(t.sets, "set")) · \(Fmt.weight(t.volume)) lb")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                    .overlay(Circle().stroke(days[i] ? Color.clear : Theme.cardBorder, lineWidth: 1))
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
