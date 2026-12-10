import GymCore
import SwiftData
import SwiftUI

/// Navigation target for a history workout.
struct WorkoutRoute: Hashable {
    let workout: Workout
    var editing = false
}

/// History tab: month sections, day headers, Strong-style cards, search, calendar.
/// Only dates are touched up front; card and header stats are computed lazily as rows scroll in.
struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
    @State private var path: [WorkoutRoute] = []
    @State private var search = ""
    @State private var matches: Set<PersistentIdentifier>?
    @State private var showCalendar = false
    @State private var scrollTarget: Date?
    private let debugScreen: String?

    init(debugScreen: String? = nil) {
        self.debugScreen = debugScreen
        #if DEBUG
        if debugScreen == nil { HistoryDebug.presentIfRequested() }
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
            let d = cal.startOfDay(for: w.startedAt)
            if d != dayDate { flush(); dayDate = d; dayWorkouts = [] }
            dayWorkouts.append(w)
        }
        flush()
        return result
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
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
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    search = ""
                    // Let the unfiltered list lay out before jumping.
                    DispatchQueue.main.async {
                        proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.06)) // clear of the pinned month header
                        scrollTarget = nil
                    }
                }
            }
            .background(Theme.bg)
            .navigationTitle("History")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: "Workout or exercise")
            .task(id: search) {
                let q = search
                if q.trimmingCharacters(in: .whitespaces).isEmpty { matches = nil; return }
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                matches = HistoryStats.workoutIDs(matching: q, in: context)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Calendar") { showCalendar = true }
                        .font(.system(size: 17))
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .sheet(isPresented: $showCalendar) {
                HistoryCalendarView(workouts: workouts) { day in
                    showCalendar = false
                    scrollTarget = day
                }
            }
            .navigationDestination(for: WorkoutRoute.self) { route in
                WorkoutDetailView(workout: route.workout, startEditing: route.editing)
            }
        }
        .onAppear(perform: applyDebugScreen)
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
        VStack(spacing: 8) {
            Image(systemName: matches == nil ? "clock" : "magnifyingglass")
                .font(.system(size: 32))
            Text(matches == nil ? "No workouts yet" : "No workouts match \"\(search)\"")
                .font(.system(size: 16, weight: .semibold))
            if matches == nil { Text("Finished workouts show up here.").font(.system(size: 14)) }
        }
        .foregroundStyle(Theme.textDim)
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func applyDebugScreen() {
        #if DEBUG
        guard let debugScreen, path.isEmpty else { return }
        switch debugScreen {
        case "calendar": showCalendar = true
        case "historyJump":
            // Same path as tapping a calendar day: jump to the day of the 700th newest workout.
            if workouts.count > 700 { scrollTarget = Stats.calendar.startOfDay(for: workouts[700].startedAt) }
        case "historyDetail", "historyEdit":
            // Newest workout with notes, else the newest workout.
            let w = workouts.first { !$0.notes.isEmpty } ?? workouts.first
            if let w { path = [WorkoutRoute(workout: w, editing: debugScreen == "historyEdit")] }
        default: break
        }
        #endif
    }
}
