import Charts
import GymCore
import SwiftData
import SwiftUI

/// Keeps the last computed dashboard across tab switches; recomputes off the main thread only when workouts change.
@MainActor @Observable
final class ProfileDashboardModel {
    static let shared = ProfileDashboardModel()
    private(set) var dashboard: ProfileDashboard?
    /// Start of the newest finished workout.
    private(set) var lastWorkout: Date?
    private var key: String?
    private var loading = false

    /// Everything was replaced (backup restored): the change check below could miss it.
    func reset() { key = nil; dashboard = nil; RecapStore.shared.reset() }

    /// Cheap change check: finished-workout count + newest end time (+ the day, so "this week" rolls over).
    func refresh(container: ModelContainer) async {
        let context = container.mainContext
        let count = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        var newest = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil },
                                              sortBy: [SortDescriptor(\.endedAt, order: .reverse)])
        newest.fetchLimit = 1
        let now = RecapClock.now()
        RecapStore.shared.prepare(context, now: now)
        let latest = (try? context.fetch(newest))?.first
        let last = latest?.endedAt?.timeIntervalSince1970 ?? 0
        let newKey = "\(count)|\(last)|\(Stats.calendar.startOfDay(for: now).timeIntervalSince1970)"
        guard newKey != key, !loading else { return }
        loading = true
        defer { loading = false }
        if let d = try? await ProfileStats.loadDashboard(container: container, now: now, media: MediaLibrary.media) {
            dashboard = d
            lastWorkout = RecapStore.shared.newest
            key = newKey
        }
    }
}

/// Pushed screens inside Profile's NavigationStack.
enum ProfileRoute: Hashable {
    case measurements
    case records(Exercise)
}

struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(AppSettings.Key.weeklyGoal, store: GymStore.sharedDefaults) private var weeklyGoal = 3
    @State private var model = ProfileDashboardModel.shared
    @State private var countMode: CountMode = .gymDays
    @Environment(RootSheets.self) private var sheets
    @State private var path = NavigationPath()
    @State private var partsRange: StatsRange = .weeks4
    @State private var topRange: StatsRange = .months3

    enum CountMode: String, CaseIterable { case gymDays = "Gym days", workouts = "Workouts" }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if model.dashboard?.totals.workouts != 0 { RecapCard { sheets.shown = .recap } }
                        BodyCard()
                        if let d = model.dashboard {
                            if d.totals.workouts == 0 {
                                emptyState
                            } else {
                                weekCompare(d)
                                weekChart(d)
                                statsGrid(d)
                                recentPRs(d).id("prs")
                                bodyParts(d).id("bodyParts")
                                topExercises(d).id("top")
                                MusclesSection(rows: d.muscles, scores: d.muscleScores).id("muscles")
                            }
                            measurementsRow.id("measurements")
                        } else {
                            skeleton
                        }
                    }
                    .padding(16)
                }
                .onAppear {
                    #if DEBUG
                    let anchors = ["muscles": "muscles", "profilePRs": "prs", "profileParts": "bodyParts",
                                   "profileTop": "top", "profileBottom": "measurements"]
                    if let screen = UserDefaults.standard.string(forKey: "gymlogScreen"), let anchor = anchors[screen] {
                        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { proxy.scrollTo(anchor, anchor: .top) } }
                    }
                    #endif
                }
                .pinnedTopBar("Profile")
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ProfileRoute.self) { route in
                switch route {
                case .measurements: MeasureView()
                case .records(let exercise): ExerciseDetailView(exercise: exercise, tab: .records)
                }
            }
            .navigationDestination(for: MeasurementKind.self) { MeasureDetailView(kind: $0) }
            #if DEBUG
            .task {
                let screen = UserDefaults.standard.string(forKey: "gymlogScreen")
                if screen == "measure" || screen == "measureDetail" {
                    try? await Task.sleep(for: .milliseconds(1200))
                    path.append(ProfileRoute.measurements)
                    if screen == "measureDetail" { path.append(MeasurementKind.bodyWeight) }
                }
                // `-gymlogScreen settings...` (`SettingsRoute.debugPath`): a restored workout sheet is up at launch and
                // SwiftUI drops a second sheet presented over it, so wait until it is minimised (WorkoutDebug does
                // that) and gone.
                guard screen?.hasPrefix("settings") == true || RecapDebug.kind != nil else { return }
                while session.isExpanded || session.presentedSummary != nil { try? await Task.sleep(for: .milliseconds(200)) }
                // 1.5 s: since pass 4 the tab is a TabView page built when selected, and a sheet asked for before it
                // is on screen is dropped.
                try? await Task.sleep(for: .milliseconds(1500))
                sheets.shown = RecapDebug.kind != nil ? .recap : .settings
            }
            #endif
            // Refreshes each time the tab comes into view or Settings closes (and once when the page is first built, so
            // a swipe from History already shows numbers).
            .task(id: sheets.shown == .settings) { if sheets.shown != .settings { await model.refresh(container: context.container) } }
            .onTabShown { await model.refresh(container: context.container) }
        }
    }

    // MARK: Sections

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis").font(.system(size: 32)).foregroundStyle(Theme.textDim)
            Text("No workouts yet").sectionTitle()
            Text("Finish a workout and your stats show up here.")
                .font(.subheadline).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .cardStyle()
    }

    private func weekCompare(_ d: ProfileDashboard) -> some View {
        let now = d.comparison.thisWeek, last = d.comparison.lastWeek
        let isEmpty = now.workouts == 0
        // Accessibility text sizes: the caption goes under the title, and one column (big numbers need the width).
        let header = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: 10) {
            header {
                Text("This week").sectionTitle()
                if !isEmpty {
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Overline("vs last week")
                }
            }
            if isEmpty {
                Text(Self.emptyWeek(last, lastWorkout: model.lastWorkout))
                    .appFont(15).foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("emptyWeek")
            } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2),
                      alignment: .leading, spacing: 12) {
                CompareCell(label: "Gym days", value: Double(now.gymDays), last: Double(last.gymDays))
                CompareCell(label: "Workouts", value: Double(now.workouts), last: Double(last.workouts))
                CompareCell(label: "Sets", value: Double(now.sets), last: Double(last.sets))
                CompareCell(label: "Volume", value: now.volume, last: last.volume, format: Self.shortVolume)
            }
            }
        }
        .cardStyle()
    }

    /// "No workouts this week. Last week: 3 gym days, 41 sets.", after a longer break "No workouts this week. Last: Dec 11."
    private static func emptyWeek(_ last: PeriodTotals, lastWorkout: Date?) -> String {
        guard last.workouts > 0 else {
            guard let lastWorkout else { return "No workouts this week." }
            let sameYear = Stats.calendar.isDate(lastWorkout, equalTo: RecapClock.now(), toGranularity: .year)
            return "No workouts this week. Last: \(RecapText.format(lastWorkout, sameYear ? "MMM d" : "MMM d, yyyy"))."
        }
        return "No workouts this week. Last week: \(HistoryFmt.plural(last.gymDays, "gym day")), \(HistoryFmt.plural(last.sets, "set"))."
    }

    private func weekChart(_ d: ProfileDashboard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Per week").sectionTitle()
                    Spacer()
                    countPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Per week").sectionTitle()
                    countPicker
                }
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
                // Every 3rd week, ending on this week, so 12 labels don't collide.
                AxisMarks(values: d.weeks.enumerated().filter { (d.weeks.count - 1 - $0.offset) % 3 == 0 }.map(\.element.weekStart)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), centered: true)
                        .foregroundStyle(Theme.textDim)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Theme.field)
                    AxisValueLabel().foregroundStyle(Theme.textDim)
                }
            }
            .frame(height: 180)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // axis labels collide above this
            Text(countMode == .gymDays ? "Days you trained each week, last 12 weeks. Weeks start Monday."
                                       : "Each exercise you log is its own workout.")
                .font(.caption).foregroundStyle(Theme.textDim)
        }
        .cardStyle()
    }

    private var countPicker: some View {
        PillPicker(selection: $countMode, items: CountMode.allCases.map { ($0, $0.rawValue) })
    }

    private func statsGrid(_ d: ProfileDashboard) -> some View {
        let time = StatTile(value: Self.hours(d.totals.duration), label: "Total time", icon: "clock")
        return VStack(spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                if d.weekStreak > 0 { StatTile(value: "\(d.weekStreak)", label: "Week streak", icon: "flame.fill") }
                StatTile(value: "\(d.longestStreak)", label: "Most weeks in a row", icon: "trophy")
                StatTile(value: Fmt.weight(Double(d.totals.gymDays)), label: "Gym days", icon: "figure.strengthtraining.traditional")
                StatTile(value: Fmt.weight(Double(d.totals.workouts)), label: "Workouts", icon: "list.bullet")
                StatTile(value: d.averageVisit.map(Fmt.duration) ?? "-", label: "Average visit", icon: "stopwatch")
                StatTile(value: d.usualStartHour.map(Self.hourRange) ?? "-", label: "Usual start time", icon: "sun.max")
                StatTile(value: "\(d.gymDaysThisMonth)", label: "Gym days this month", icon: "calendar")
                StatTile(value: Fmt.weight(Double(d.totalSets)), label: "Total sets", icon: "square.stack.3d.up")
                StatTile(value: Self.shortVolume(d.totals.volume), label: "Total volume", icon: "scalemass")
                if d.weekStreak > 0 { time }
            }
            if d.weekStreak == 0 { time } // nine tiles: the last one takes the full width
        }
    }

    private func recentPRs(_ d: ProfileDashboard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent PRs").sectionTitle().padding(.bottom, 4)
            if d.recentPRs.isEmpty {
                Text("No PRs yet.").foregroundStyle(Theme.textDim).padding(.vertical, 8)
            }
            ForEach(Array(d.recentPRs.enumerated()), id: \.element.id) { i, pr in
                Button { openRecords(pr.exerciseName) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trophy.fill").font(.system(size: 14)).foregroundStyle(Theme.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pr.exerciseName).rowTitle().foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                            Text("\(Fmt.set(weight: pr.weight, reps: pr.reps).timesSign) · \(pr.kinds.joined(separator: ", "))")
                                .font(.caption).foregroundStyle(Theme.textDim)
                            // Accessibility text sizes: the date under the name, which then gets the full width.
                            if typeSize.isAccessibilitySize { Text(Fmt.relative(pr.date)).font(.caption).foregroundStyle(Theme.textDim) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if !typeSize.isAccessibilitySize { Text(Fmt.relative(pr.date)).font(.caption).foregroundStyle(Theme.textDim) }
                        RowChevron()
                    }
                    .frame(minHeight: 44)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("recentPR")
                if i < d.recentPRs.count - 1 { Divider().overlay(Theme.cardBorder) }
            }
        }
        .cardStyle()
    }

    private func rangePicker(_ selection: Binding<StatsRange>) -> some View {
        PillPicker(selection: selection, items: StatsRange.allCases.map { ($0, $0.short) })
    }

    private func bodyParts(_ d: ProfileDashboard) -> some View {
        let rows = d.bodyParts[partsRange] ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Text("Sets per body part").sectionTitle()
            rangePicker($partsRange)
            Chart(rows) { row in
                BarMark(x: .value("Sets", row.sets), y: .value("Body part", row.bodyPart.displayName))
                    .foregroundStyle(row.sets == 0 ? Theme.textFaint : Theme.accent)
                    .cornerRadius(3)
                    .annotation(position: .trailing) {
                        Text("\(row.sets)").font(.caption.monospacedDigit()).foregroundStyle(row.sets == 0 ? Theme.textDim : Theme.text)
                    }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks { _ in AxisValueLabel().foregroundStyle(Theme.text).font(.subheadline) }
            }
            .chartXScale(domain: 0...max(1, Double(rows.map(\.sets).max() ?? 1) * 1.15))
            .frame(height: CGFloat(max(rows.count, 1)) * 30)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // axis labels collide above this
            Text("Working sets, warm-ups not counted. 0 = not trained in this range.")
                .font(.caption).foregroundStyle(Theme.textDim)
        }
        .cardStyle()
    }

    private func topExercises(_ d: ProfileDashboard) -> some View {
        let rows = d.topBySets[topRange] ?? []
        return VStack(alignment: .leading, spacing: 0) {
            Text("Top exercises").sectionTitle().padding(.bottom, 10)
            rangePicker($topRange).padding(.bottom, 6)
            if rows.isEmpty {
                Text("No sets in this range.").foregroundStyle(Theme.textDim).padding(.vertical, 8)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                // Accessibility text sizes: the 1RM and arrow move under the name, which then gets the full width.
                let stacked = typeSize.isAccessibilitySize
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1)").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textDim)
                        .frame(minWidth: 20, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).rowTitle().foregroundStyle(Theme.text)
                        Text("\(Fmt.weight(Double(item.sets))) sets · \(HistoryFmt.plural(item.sessions, "session"))")
                            .font(.caption).foregroundStyle(Theme.textDim)
                        if stacked { oneRM(item) }
                    }
                    if !stacked {
                        Spacer(minLength: 8)
                        oneRM(item)
                    }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityValue(item.trend.map { "est. 1RM trend \($0.rawValue)" } ?? "")
                if i < rows.count - 1 { Divider().overlay(Theme.cardBorder) }
            }
            Text("Best estimated 1RM in the range; the arrow compares its second half with its first.")
                .font(.caption).foregroundStyle(Theme.textDim).padding(.top, 6)
        }
        .cardStyle()
    }

    private func oneRM(_ item: TopExercise) -> some View {
        HStack(spacing: 8) {
            if let e = item.bestOneRM {
                Text("1RM \(Fmt.weight(lb: e, whole: true))").font(.subheadline.monospacedDigit())
            }
            trendIcon(item.trend)
        }
    }

    @ViewBuilder private func trendIcon(_ trend: Trend?) -> some View {
        switch trend {
        case .up: Image(systemName: "arrow.up.right").foregroundStyle(Theme.good)
        case .down: Image(systemName: "arrow.down.right").foregroundStyle(Theme.danger)
        case .flat: Image(systemName: "arrow.right").foregroundStyle(Theme.textDim)
        case nil: Image(systemName: "minus").foregroundStyle(Theme.textFaint)
        }
    }

    private var measurementsRow: some View {
        NavigationLink(value: ProfileRoute.measurements) {
            HStack(spacing: 10) {
                RowIcon(systemImage: "ruler.fill")
                Text("Body measurements").rowTitle()
                Spacer()
                RowChevron()
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .cardStyle()
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("bodyMeasurements")
    }

    private func openRecords(_ name: String) {
        let fetch = FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == name })
        if let exercise = try? context.fetch(fetch).first { path.append(ProfileRoute.records(exercise)) }
    }

    private var skeleton: some View {
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.card).frame(height: 250)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.card).frame(height: 72) }
            }
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.card).frame(height: 200)
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading stats")
    }

    /// Stored lb 1,234,567 -> "1.23M lb", 98,000 -> "98k lb", 950 -> "950 lb" (or the same in kg).
    static func shortVolume(_ lb: Double) -> String {
        let unit = WeightUnit.current, v = unit.display(lb)
        if v >= 1_000_000 { return "\(Fmt.weight((v / 10_000).rounded() / 100))M \(unit.label)" }
        if v >= 10_000 { return "\(Fmt.weight((v / 1000).rounded()))k \(unit.label)" }
        return "\(Fmt.weight(v.rounded())) \(unit.label)"
    }

    /// Whole hours ("231 h"), or minutes under an hour.
    static func hours(_ seconds: TimeInterval) -> String {
        seconds >= 3600 ? "\(Fmt.weight((seconds / 3600).rounded())) h" : Fmt.duration(seconds)
    }

    /// 18 -> "6-7 PM", 11 -> "11 AM-12 PM".
    static func hourRange(_ h: Int) -> String {
        func label(_ h: Int) -> (String, String) { ("\(h % 12 == 0 ? 12 : h % 12)", h % 24 < 12 ? "AM" : "PM") }
        let (a, am) = label(h), (b, bm) = label(h + 1)
        return am == bm ? "\(a)–\(b) \(bm)" : "\(a) \(am)–\(b) \(bm)"
    }
}

/// "3" with "▲ 1 vs 2 last week" under it.
private struct CompareCell: View {
    let label: String
    let value: Double
    let last: Double
    var format: (Double) -> String = { Fmt.weight($0) }

    var body: some View {
        let delta = value - last
        VStack(alignment: .leading, spacing: 2) {
            Overline(label)
            Text(format(value)).bigNumber()
            HStack(spacing: 3) {
                if delta != 0 {
                    Image(systemName: delta > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 8))
                    Text(format(abs(delta)))
                } else {
                    Text("same")
                }
                Text("· \(format(last)) last")
                    .foregroundStyle(Theme.textDim)
            }
            .appFont(12, .medium, mono: true)
            .foregroundStyle(delta > 0 ? Theme.good : Theme.textDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(format(value)) this week, \(format(last)) last week")
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).appFont(13, .semibold).foregroundStyle(Theme.textDim).frame(height: 16)
            Text(value).bigNumber()
            Overline(label).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// "Muscles this week": counted sets per body part this week vs the 4-week average.
private struct MusclesSection: View {
    let rows: [BodyPartSets]
    let scores: [MuscleRegion: Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Muscles this week").sectionTitle()
                Text("Working sets per body part, warm-ups not counted.").font(.caption).foregroundStyle(Theme.textDim)
            }
            WeekMuscleDiagram(scores: scores)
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
                        Bar(fraction: row.average / scale, color: Theme.chartSecondary, height: 4)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.bodyPart.displayName): \(row.thisWeek) sets this week, 4-week average \(Self.avg(row.average))")
                }
                HStack(spacing: 14) {
                    Legend(color: Theme.accent, text: "This week")
                    Legend(color: Theme.chartSecondary, text: "Avg of last 4 weeks")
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

/// "This week so far": front/back figures coloured by weighted working sets per muscle (primary 1, secondary 0.5),
/// three tiers, plus a legend and the main groups not hit yet. Logic in `MuscleCoverage`.
private struct WeekMuscleDiagram: View {
    let scores: [MuscleRegion: Double]

    static let tierColors = MuscleDiagram.tierColors
    private static let tierLabels = MuscleDiagram.tierLabels

    var body: some View {
        let fills = MuscleDiagram.tierFills(scores)
        let missing = MuscleCoverage.notHit(scores)
        VStack(alignment: .leading, spacing: 10) {
            Text("This week so far").font(.subheadline.weight(.semibold))
            MuscleDiagram(fills: fills, spacing: 24)
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Muscles trained this week")
                .accessibilityValue(description)
                .accessibilityIdentifier("weekMuscleDiagram")
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { tier in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3).fill(Self.tierColors[tier]).frame(width: 12, height: 12)
                        Text(Self.tierLabels[tier]).font(.caption).foregroundStyle(Theme.textDim)
                    }
                }
            }
            .accessibilityHidden(true)
            Text(missing.isEmpty ? "Every main muscle group trained this week."
                                 : "Not hit yet: " + missing.map(\.displayName).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(missing.isEmpty ? Theme.good : Theme.textDim)
                .accessibilityIdentifier("weekNotHit")
        }
        .padding(.bottom, 4)
    }

    private var description: String {
        let trained = MuscleRegion.bodyOrder.filter { (scores[$0] ?? 0) > 0 }
        guard !trained.isEmpty else { return "Nothing yet" }
        return trained.map { "\($0.displayName) \(Fmt.weight(scores[$0]!)) sets" }.joined(separator: ", ")
    }
}

/// Height and weight at the top of Profile. Weight = latest body-weight entry (tap: the body-weight screen);
/// height = a `.height` measurement in inches, edited in feet and inches.
private struct BodyCard: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<BodyMeasurement> { $0.kindRaw == "bodyWeight" || $0.kindRaw == "height" },
           sort: \BodyMeasurement.date, order: .reverse)
    private var entries: [BodyMeasurement]
    @State private var editingHeight = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let weight = entries.first { $0.kind == .bodyWeight }
        let height = entries.first { $0.kind == .height }
        // Accessibility text sizes: one above the other, so "Height" never breaks mid-word.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Button { editingHeight = true } label: {
                cell("Height", value: height.map { HeightUnit.current.heightText($0.value) }, empty: "Add height", icon: "ruler")
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("bodyHeight")
            NavigationLink(value: MeasurementKind.bodyWeight) {
                cell("Weight", value: weight.map { MeasureFormat.value($0.value, .bodyWeight) }, empty: "Add weight", icon: "scalemass")
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("bodyWeight")
        }
        .sheet(isPresented: $editingHeight) { HeightSheet(current: height) }
        #if DEBUG
        .task { MeasureDebug.seedIfRequested(context: context) }
        #endif
    }

    private func cell(_ label: String, value: String?, empty: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: icon).font(.caption).foregroundStyle(Theme.textDim)
            Text(value ?? empty)
                .font(value == nil ? .body.weight(.semibold) : .title3.bold())
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .cardStyle()
    }
}

/// Feet + inches wheels, or one cm wheel (Settings > Units). Saving updates the one height entry (or adds it).
struct HeightSheet: View {
    let current: BodyMeasurement?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var feet = 5
    @State private var inches = 9
    @State private var cm = 175
    private let unit = HeightUnit.current

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                if unit == .cm {
                    Picker("Centimeters", selection: $cm) {
                        ForEach(90...250, id: \.self) { Text("\($0) cm").tag($0) }
                    }
                } else {
                    Picker("Feet", selection: $feet) {
                        ForEach(3...8, id: \.self) { Text("\($0) ft").tag($0) }
                    }
                    Picker("Inches", selection: $inches) {
                        ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                    }
                }
            }
            .pickerStyle(.wheel)
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            .background(Theme.bg)
            .navigationTitle("Height")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.accessibilityIdentifier("saveHeight") }
            }
        }
        .presentationDetents([.medium])
        .presentationBackground(Theme.bg)
        .onAppear {
            if let current {
                (feet, inches) = BodyHeight.parts(current.value)
                cm = Int((current.value * HeightUnit.cmPerInch).rounded())
            }
        }
    }

    private func save() {
        let value = unit == .cm ? Double(cm) / HeightUnit.cmPerInch : BodyHeight.inches(feet: feet, inches: inches)
        if let current {
            current.value = value
            current.date = Date()
        } else {
            context.insert(BodyMeasurement(kind: .height, value: value))
        }
        context.saveOrReport()
        dismiss()
    }
}
