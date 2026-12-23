import Charts
import GymCore
import SwiftData
import SwiftUI

/// Exercise detail with About / History / Charts / Records. Public entry point for other screens
/// (the active workout links here): `ExerciseDetailView(exercise:)`.
struct ExerciseDetailView: View {
    enum Tab: String, CaseIterable { case about = "About", history = "History", charts = "Charts", records = "Records" }

    let exercise: Exercise
    @State private var tab: Tab
    /// nil until the first load is done (a few hundredths of a second), so no tab flashes its empty state first.
    @State private var summary: HistoryStats.ExerciseSummary?
    @Environment(\.modelContext) private var context
    @Environment(\.isActiveTab) private var isActiveTab
    @State private var editing = false

    init(exercise: Exercise, tab: Tab = .about) {
        self.exercise = exercise
        var initial = tab
        #if DEBUG
        switch HistoryDebug.current {
        case "exerciseHistory": initial = .history
        case "exerciseCharts": initial = .charts
        case "exerciseRecords", "exerciseEmpty": initial = .records
        default: break
        }
        #endif
        _tab = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            UnderlineTabs(selection: $tab, items: Tab.allCases.map { ($0, $0.rawValue) })
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

            ScrollView {
                Group {
                    switch tab {
                    case .about: about
                    case .history: if let summary { ExerciseHistoryList(sessions: summary.sessions) }
                    case .charts: if let summary { ExerciseChartsView(points: summary.points) }
                    case .records:
                        if let summary {
                            ExerciseRecordsView(records: summary.records, repBests: summary.repBests, sessions: summary.points.count)
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) { ExerciseEditView(exercise: exercise) }
        // Again when he comes back to this tab: a set edited in History must show here.
        .task(id: LoadKey(entries: exercise.workoutEntries.count, active: isActiveTab)) {
            guard isActiveTab || summary == nil else { return }
            let loaded = await HistoryStats.summary(exerciseID: exercise.id, container: context.container)
            if !Task.isCancelled { summary = loaded }
        }
    }

    private struct LoadKey: Hashable { let entries: Int; let active: Bool }

    private var about: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExerciseAboutView(exercise: exercise)
                .padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 8) {
                infoRow("Category", exercise.category.displayName)
                infoRow("Body part", exercise.bodyPart.displayName)
                infoRow("Times performed", summary.map { "\($0.points.count)" } ?? " ")
                infoRow("Type", exercise.isCustom ? "Custom" : "Built-in")
            }
            .cardStyle()
            VStack(alignment: .leading, spacing: 6) {
                Text("Notes").appFont(15, .semibold).foregroundStyle(Theme.text)
                Text(exercise.notes.isEmpty ? "No notes yet. Tap Edit to add some."
                                            : exercise.notes)
                    .appFont(15)
                    .foregroundStyle(exercise.notes.isEmpty ? Theme.textDim : Theme.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        AdaptiveStack {
            Text(label).foregroundStyle(Theme.textDim).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).foregroundStyle(Theme.text)
        }
        .appFont(15)
    }
}

/// Every finished session of an exercise, newest first (worked out once, see `HistoryStats.sessions`).
private struct ExerciseHistoryList: View {
    let sessions: [HistoryStats.ExerciseSession]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if sessions.isEmpty {
                EmptyStateView(icon: "clock", title: "No history yet", hint: "Finished workouts with this exercise show up here.")
            }
            ForEach(sessions) { session in
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.workoutName).appFont(17, .semibold).foregroundStyle(Theme.text)
                    Text(HistoryFmt.dateTime(session.date))
                        .appFont(13).foregroundStyle(Theme.textDim)
                    ForEach(session.sets) { set in SessionSetRow(set: set) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle(padding: 14)
            }
        }
    }
}

private struct SessionSetRow: View {
    let set: HistoryStats.ExerciseSession.SetLine

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            SetMarker(type: set.type, number: set.number)
            AdaptiveStack {
                HStack {
                    Text(set.text.timesSign).foregroundStyle(Theme.text)
                    if set.isPR { Image(systemName: "trophy.fill").font(.system(size: 11)).foregroundStyle(Theme.gold) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let oneRM = set.oneRM { Text(oneRM).foregroundStyle(Theme.textDim) }
            }
        }
        .appFont(15, mono: true)
    }
}
