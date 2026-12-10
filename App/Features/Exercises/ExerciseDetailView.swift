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
    @State private var points: [HistoryStats.SessionPoint] = []
    @State private var repBests: [HistoryStats.RepBest] = []
    @State private var records = ExerciseRecords()
    @State private var loaded = false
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
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ScrollView {
                Group {
                    switch tab {
                    case .about: about
                    case .history: ExerciseHistoryList(exercise: exercise)
                    case .charts: ExerciseChartsView(points: points)
                    case .records: ExerciseRecordsView(records: records, repBests: repBests, sessions: points.count)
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
        .task(id: exercise.workoutEntries.count) {
            points = HistoryStats.sessionPoints(for: exercise)
            repBests = HistoryStats.repBests(for: exercise)
            records = Stats.records(for: exercise)
            loaded = true
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExerciseAboutView(exercise: exercise)
                .padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 8) {
                infoRow("Category", exercise.category.displayName)
                infoRow("Body part", exercise.bodyPart.displayName)
                infoRow("Times performed", loaded ? "\(points.count)" : "")
                infoRow("Type", exercise.isCustom ? "Custom" : "Built-in")
            }
            .cardStyle()
            VStack(alignment: .leading, spacing: 6) {
                Text("Notes").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                Text(exercise.notes.isEmpty ? "No notes yet. Tap Edit to add some."
                                            : exercise.notes)
                    .font(.system(size: 15))
                    .foregroundStyle(exercise.notes.isEmpty ? Theme.textDim : Theme.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textDim)
            Spacer()
            Text(value).foregroundStyle(Theme.text)
        }
        .font(.system(size: 15))
    }
}

/// Every finished session of an exercise, newest first.
private struct ExerciseHistoryList: View {
    let exercise: Exercise

    var body: some View {
        let entries = Stats.history(for: exercise)
        LazyVStack(alignment: .leading, spacing: 10) {
            if entries.isEmpty {
                Text("No history yet. Finished workouts with this exercise show up here.")
                    .foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.workout?.name ?? "").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(entry.workout.map { HistoryFmt.dateTime($0.startedAt) } ?? "")
                        .font(.system(size: 13)).foregroundStyle(Theme.textDim)
                    let sets = entry.sortedSets
                    ForEach(Array(sets.enumerated()), id: \.element.id) { i, set in
                        HStack {
                            SetMarker(set: set, number: sets[..<i].filter { $0.type != .warmup }.count + 1)
                            Text(Fmt.set(weight: set.weight, reps: set.reps).timesSign).foregroundStyle(Theme.text)
                            if set.isPR { Image(systemName: "trophy.fill").font(.system(size: 11)).foregroundStyle(Theme.gold) }
                            Spacer()
                            Text(Stats.oneRepMax(weight: set.weight ?? 0, reps: set.reps ?? 0)
                                    .flatMap { $0 > 0 && set.type != .warmup ? "1RM \(Fmt.weight($0.rounded()))" : nil } ?? "")
                                .foregroundStyle(Theme.textDim)
                        }
                        .font(.system(size: 15)).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle(padding: 14)
            }
        }
    }
}
