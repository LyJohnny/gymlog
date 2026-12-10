import Charts
import GymCore
import SwiftData
import SwiftUI

/// Keeps the last computed dashboard across tab switches; recomputes off the main thread only when workouts change.
@MainActor @Observable
final class ProfileDashboardModel {
    static let shared = ProfileDashboardModel()
    private(set) var dashboard: ProfileDashboard?
    private var key: String?
    private var loading = false

    /// Cheap change check: finished-workout count + newest end time (+ the day, so "this week" rolls over).
    func refresh(container: ModelContainer) async {
        let context = container.mainContext
        let count = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        var newest = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil },
                                              sortBy: [SortDescriptor(\.endedAt, order: .reverse)])
        newest.fetchLimit = 1
        let last = (try? context.fetch(newest).first?.endedAt?.timeIntervalSince1970) ?? 0
        let newKey = "\(count)|\(last)|\(Stats.calendar.startOfDay(for: Date()).timeIntervalSince1970)"
        guard newKey != key, !loading else { return }
        loading = true
        defer { loading = false }
        if let d = try? await ProfileStats.loadDashboard(container: container) {
            dashboard = d
            key = newKey
        }
    }
}

struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @AppStorage(AppSettings.Key.weeklyGoal, store: GymStore.sharedDefaults) private var weeklyGoal = 3
    @State private var model = ProfileDashboardModel.shared
    @State private var countMode: CountMode = .gymDays
    @State private var showSettings = false

    init() {
        #if DEBUG
        MeasureDebug.selectTabIfRequested()
        #endif
    }

    enum CountMode: String, CaseIterable { case gymDays = "Gym days", workouts = "Workouts" }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let d = model.dashboard {
                            weekChart(d)
                            statsGrid(d)
                            MusclesSection(rows: d.muscles).id("muscles")
                            topExercises(d)
                        } else {
                            skeleton
                        }
                    }
                    .padding(16)
                }
                .onAppear {
                    #if DEBUG
                    let screen = UserDefaults.standard.string(forKey: "gymlogScreen")
                    if screen == "muscles" {
                        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { proxy.scrollTo("muscles", anchor: .top) } }
                    }
                    #endif
                }
            }
            .background(Theme.bg)
            .navigationTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                ProfileSettingsView()
            }
            #if DEBUG
            .task {
                // `-gymlogScreen settings|settingsData`: a restored workout sheet is up at launch and SwiftUI drops a
                // second sheet presented over it, so wait until it is minimised (WorkoutDebug does that) and gone.
                let screen = UserDefaults.standard.string(forKey: "gymlogScreen")
                guard screen == "settings" || screen == "settingsData" else { return }
                while session.isExpanded || session.presentedSummary != nil { try? await Task.sleep(for: .milliseconds(200)) }
                try? await Task.sleep(for: .milliseconds(700))
                showSettings = true
            }
            #endif
            .task(id: showSettings) {
                if !showSettings { await model.refresh(container: context.container) }
            }
        }
    }

    // MARK: Sections

    private func weekChart(_ d: ProfileDashboard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Per week").font(.headline)
                Spacer()
                Picker("Count", selection: $countMode) {
                    ForEach(CountMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }
            Chart {
                ForEach(d.weeks) { week in
                    BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear),
                            y: .value("Count", countMode == .gymDays ? week.gymDays : week.workouts))
                        .foregroundStyle(Theme.accent)
                        .cornerRadius(3)
                }
                if countMode == .gymDays {
                    RuleMark(y: .value("Goal", weeklyGoal))
                        .foregroundStyle(Theme.good)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .accessibilityLabel("Weekly goal")
                        .accessibilityValue("\(weeklyGoal) gym days")
                        .annotation(position: .top, alignment: .leading) {
                            Text("Goal \(weeklyGoal)").font(.caption2.bold()).foregroundStyle(Theme.good)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: d.weeks.map(\.weekStart)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), centered: true)
                        .foregroundStyle(Theme.textDim)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Theme.cardBorder)
                    AxisValueLabel().foregroundStyle(Theme.textDim)
                }
            }
            .frame(height: 180)
            Text(countMode == .gymDays ? "Days you trained each week. Weeks start Monday."
                                       : "Each exercise you log is its own workout.")
                .font(.caption).foregroundStyle(Theme.textDim)
        }
        .cardStyle()
    }

    private func statsGrid(_ d: ProfileDashboard) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(value: "\(d.weekStreak)", label: "Week streak", icon: "flame.fill")
            StatTile(value: "\(d.gymDaysThisMonth)", label: "Gym days this month", icon: "calendar")
            StatTile(value: Fmt.weight(Double(d.totals.workouts)), label: "Workouts", icon: "list.bullet")
            StatTile(value: Fmt.weight(Double(d.totals.gymDays)), label: "Gym days", icon: "figure.strengthtraining.traditional")
            StatTile(value: Self.shortVolume(d.totals.volume), label: "Total volume", icon: "scalemass")
            StatTile(value: Self.hours(d.totals.duration), label: "Total time", icon: "clock")
        }
    }

    private func topExercises(_ d: ProfileDashboard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Most trained").font(.headline).padding(.bottom, 8)
            if d.topExercises.isEmpty {
                Text("No workouts yet.").foregroundStyle(Theme.textDim)
            }
            ForEach(Array(d.topExercises.enumerated()), id: \.element.id) { i, item in
                HStack {
                    Text("\(i + 1)").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textDim).frame(width: 20, alignment: .leading)
                    Text(item.name).foregroundStyle(Theme.accent).lineLimit(1)
                    Spacer()
                    Text("\(Fmt.weight(Double(item.sessions))) sessions").font(.subheadline).foregroundStyle(Theme.textDim)
                }
                .padding(.vertical, 8)
                if i < d.topExercises.count - 1 { Divider().overlay(Theme.cardBorder) }
            }
        }
        .cardStyle()
    }

    private var skeleton: some View {
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.field).frame(height: 250)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.field).frame(height: 72) }
            }
            RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.field).frame(height: 200)
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading stats")
    }

    /// 1,234,567 -> "1.23M lb", 98,000 -> "98k lb", 950 -> "950 lb".
    static func shortVolume(_ v: Double) -> String {
        if v >= 1_000_000 { return String(format: "%.2fM lb", v / 1_000_000) }
        if v >= 10_000 { return "\(Fmt.weight((v / 1000).rounded()))k lb" }
        return "\(Fmt.weight(v.rounded())) lb"
    }

    /// Whole hours ("231 h"), or minutes under an hour.
    static func hours(_ seconds: TimeInterval) -> String {
        seconds >= 3600 ? "\(Fmt.weight((seconds / 3600).rounded())) h" : Fmt.duration(seconds)
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.caption).foregroundStyle(Theme.accent).frame(height: 16)
            Text(value).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Theme.textDim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// "Muscles this week": counted sets per body part this week vs the 4-week average.
private struct MusclesSection: View {
    let rows: [BodyPartSets]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Muscles this week").font(.headline)
                Text("Working sets per body part, warm-ups not counted.").font(.caption).foregroundStyle(Theme.textDim)
            }
            if rows.isEmpty {
                Text("No sets in the last 5 weeks.").foregroundStyle(Theme.textDim)
            } else {
                let scale = max(1, rows.map { max(Double($0.thisWeek), $0.average) }.max() ?? 1)
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.bodyPart.displayName).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(row.thisWeek) sets").font(.subheadline.monospacedDigit())
                            Text("avg \(Self.avg(row.average))").font(.caption.monospacedDigit()).foregroundStyle(Theme.textDim)
                                .frame(minWidth: 52, alignment: .trailing)
                        }
                        Bar(fraction: Double(row.thisWeek) / scale, color: Theme.accent, height: 10)
                        Bar(fraction: row.average / scale, color: Theme.textDim.opacity(0.6), height: 4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.bodyPart.displayName): \(row.thisWeek) sets this week, 4-week average \(Self.avg(row.average))")
                }
                HStack(spacing: 14) {
                    Legend(color: Theme.accent, text: "This week")
                    Legend(color: Theme.textDim.opacity(0.6), text: "Avg of last 4 weeks")
                }
                .padding(.top, 2)
            }
        }
        .cardStyle()
    }

    static func avg(_ v: Double) -> String { Fmt.weight((v * 10).rounded() / 10) }

    private struct Bar: View {
        let fraction: Double
        let color: Color
        let height: CGFloat
        var body: some View {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.field)
                    Capsule().fill(color).frame(width: max(fraction > 0 ? height : 0, geo.size.width * min(1, fraction)))
                }
            }
            .frame(height: height)
        }
    }

    private struct Legend: View {
        let color: Color
        let text: String
        var body: some View {
            HStack(spacing: 5) {
                Capsule().fill(color).frame(width: 14, height: 6)
                Text(text).font(.caption).foregroundStyle(Theme.textDim)
            }
        }
    }
}
