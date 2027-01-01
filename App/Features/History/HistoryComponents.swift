import GymCore
import SwiftData
import SwiftUI

/// Formatting helpers shared by History and Exercises.
enum HistoryFmt {
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Fmt.englishLocale // English words, the phone's date order and clock
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let monthYear = formatter("MMMMyyyy")
    private static let monthYearShort = formatter("MMMyyyy")
    private static let dayLong = formatter("EEEEMMMd")
    private static let dayShort = formatter("EEEMMMd")
    private static let dayYear = formatter("EEEMMMdyyyy")
    private static let dateTime = formatter("EEEMMMdyyyyjmm")
    private static let shortDate = formatter("MMMdyy")

    /// "NOVEMBER 2026"
    static func monthHeader(_ d: Date) -> String { monthYear.string(from: d).uppercased() }
    /// "Nov 2026"
    static func monthShort(_ d: Date) -> String { monthYearShort.string(from: d) }
    /// "Tuesday, Nov 24"
    static func cardDate(_ d: Date) -> String { dayLong.string(from: d) }
    /// "Tue, Nov 24" (adds the year when it is not this year)
    static func dayHeader(_ d: Date) -> String {
        Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? dayShort.string(from: d) : dayYear.string(from: d)
    }
    private static let timeOnly = formatter("jmm")
    /// "6:05 PM"
    static func time(_ d: Date) -> String { timeOnly.string(from: d) }
    /// "Tue, Nov 24, 2026, 6:05 PM"
    static func dateTime(_ d: Date) -> String { dateTime.string(from: d) }
    /// "6:05 PM" on the clock where the workout was done; "6:05 PM EST" when that zone isn't the phone's now.
    static func time(_ w: Workout) -> String { zoned(timeOnly, w.startedAt, w.timeZone) }
    /// "Tue, Nov 24, 2026, 6:05 PM", zoned like `time(_:)`.
    static func dateTime(_ w: Workout) -> String { zoned(dateTime, w.startedAt, w.timeZone) }
    static func dateTime(_ d: Date, in zone: TimeZone) -> String { zoned(dateTime, d, zone) }
    private static func zoned(_ f: DateFormatter, _ d: Date, _ zone: TimeZone) -> String {
        guard zone.secondsFromGMT(for: d) != TimeZone.current.secondsFromGMT(for: d) else { return f.string(from: d) }
        let local = f.copy() as! DateFormatter
        local.timeZone = zone
        return local.string(from: d) + " " + (zone.abbreviation(for: d) ?? zone.identifier)
    }
    /// "11/24/26" style short date for chart/records rows ("Nov 24, 26")
    static func short(_ d: Date) -> String { shortDate.string(from: d) }

    private static let monthDay = formatter("MMMd")
    /// "Dec 7 – 13", "Nov 30 – Dec 6", "Dec 29, 2025 – Jan 4, 2026" (year shown when not this year).
    static func weekRange(_ start: Date) -> String {
        let cal = Stats.calendar
        let end = cal.date(byAdding: .day, value: 6, to: start)!
        let now = Date()
        let startYear = cal.component(.year, from: start), endYear = cal.component(.year, from: end)
        let thisYear = cal.component(.year, from: now)
        let sameMonth = cal.isDate(start, equalTo: end, toGranularity: .month)
        var a = monthDay.string(from: start)
        var b = sameMonth ? "\(cal.component(.day, from: end))" : monthDay.string(from: end)
        if startYear != endYear { a += ", \(startYear)"; b += ", \(endYear)" } else if endYear != thisYear { b += ", \(endYear)" }
        return "\(a) – \(b)"
    }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

/// Pill label for filter menus (Exercises and History): neutral field pill when idle, white with dark text when a filter is on.
struct FilterChipLabel: View {
    let text: String
    let active: Bool
    var systemImage = "chevron.down"

    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: systemImage).font(.system(size: 11, weight: .bold))
        }
        .appFont(14, .semibold)
        .foregroundStyle(active ? Theme.bg : Theme.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .background(active ? Theme.text : Theme.field, in: Capsule())
        .contentShape(Capsule())
        .frame(minHeight: 44)
    }
}

/// The one empty state of History and the exercise detail tabs: icon, one plain line, one hint, and optionally a button.
struct EmptyStateView<Action: View>: View {
    let icon: String
    let title: String
    let hint: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 32)).accessibilityHidden(true)
            Text(title).appFont(16, .semibold)
            Text(hint).appFont(14)
            action
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .foregroundStyle(Theme.textDim)
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}

extension EmptyStateView where Action == EmptyView {
    init(icon: String, title: String, hint: String) { self.init(icon: icon, title: title, hint: hint) { EmptyView() } }
}

/// Side by side, or stacked from the left at accessibility text sizes, where two columns would break words and numbers.
struct AdaptiveStack<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                  : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
        layout { content }
    }
}

/// "1", "W", "D", "F" set marker coloured like the active-workout screen.
struct SetMarker: View {
    let type: SetType
    let number: Int

    init(type: SetType, number: Int) { self.type = type; self.number = number }
    init(set: SetEntry, number: Int) { self.init(type: set.type, number: number) }

    var body: some View {
        Text(type.letter ?? "\(number)")
            .appFont(15, .semibold)
            .foregroundStyle(color)
            .fixedSize()
            .frame(minWidth: 28)
    }

    private var color: Color {
        switch type {
        case .normal: Theme.text
        case .warmup: Theme.warmup
        case .drop: Theme.drop
        case .failure: Theme.failure
        }
    }
}

/// Small PR chips ("1RM", "WEIGHT", "VOL", "REPS") for a set.
struct PRBadges: View {
    let set: SetEntry

    var body: some View {
        HStack(spacing: 4) {
            if set.isOneRMPR { chip("1RM") }
            if set.isWeightPR { chip("WEIGHT") }
            if set.isVolumePR { chip("VOL") }
            if set.isRepPR { chip("REPS") }
        }
    }

    private func chip(_ text: String) -> some View {
        Label(text, systemImage: "trophy.fill")
            .labelStyle(PRChipLabelStyle())
    }
}

private struct PRChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.appFont(9)
            configuration.title.appFont(10, .bold)
        }
        .foregroundStyle(Theme.gold)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Theme.goldTint, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// Write actions on a finished workout (not the active one, which goes through WorkoutSession).
enum HistoryActions {
    /// Recomputes PR flags of these exercises across their history (after an edit or delete changes what came first).
    static func recomputePRs(for exercises: [Exercise], context: ModelContext) {
        do { try Stats.recomputePRs(for: exercises, in: context) } catch { assertionFailure("PR recompute failed: \(error)") }
    }

    static func delete(_ workout: Workout, context: ModelContext) {
        let exercises = workout.entries.compactMap(\.exercise)
        context.delete(workout)
        context.saveOrReport()
        recomputePRs(for: exercises, context: context)
    }

    /// Copies a workout's exercises, set values and rests into a new template at the end of the list.
    @discardableResult
    static func saveAsTemplate(_ workout: Workout, context: ModelContext) -> WorkoutTemplate {
        let maxOrder = (try? context.fetch(FetchDescriptor<WorkoutTemplate>()))?.map(\.sortOrder).max() ?? -1
        let template = WorkoutTemplate(name: workout.name, notes: workout.notes, sortOrder: maxOrder + 1,
                                       lastPerformedAt: workout.startedAt)
        context.insert(template)
        for entry in workout.sortedEntries {
            let te = TemplateExercise(order: entry.order, exercise: entry.exercise, notes: entry.notes)
            template.exercises.append(te)
            for s in entry.sortedSets {
                te.sets.append(TemplateSet(order: s.order, type: s.type, weight: s.weight, reps: s.reps,
                                           seconds: s.seconds, restSeconds: s.restSeconds))
            }
        }
        context.saveOrReport()
        return template
    }

    enum PerformResult { case started, busy }

    /// Starts a new workout with the same name, exercises, set values and rests as this one.
    @MainActor
    static func performAgain(_ workout: Workout, session: WorkoutSession, context: ModelContext) -> PerformResult {
        guard session.activeWorkout == nil else { return .busy }
        session.start(repeating: workout)
        return .started
    }
}

#if DEBUG
/// Screenshot hooks: `-gymlogScreen history|historyDetail|calendar|exercises|exerciseCharts|exerciseRecords|exerciseHistory`.
/// RootView (not ours) owns the tab selection, so the screen is shown in a DEBUG-only window above the app.
enum HistoryDebug {
    static var current: String? { UserDefaults.standard.string(forKey: "gymlogScreen") }
    private static var window: UIWindow?
    private static var started = false

    /// Called from HistoryView/ExercisesView init (both are built when the tab bar appears).
    static func presentIfRequested() {
        guard !started, let screen = current else { return }
        let history = ["history", "historyDetail", "historyEdit", "calendar", "historyWeeks", "historyWeeksOpen",
                       "historyFiltered", "historyNoMatch", "historyDay"]
        let exercises = ["exercises", "exerciseAbout", "exerciseHistory", "exerciseCharts", "exerciseRecords", "exerciseEmpty"]
        guard history.contains(screen) || exercises.contains(screen) else { return }
        started = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let container = try? AppStore.makeContainer() else { return }
            let session = WorkoutSession(context: container.mainContext)
            let root: AnyView = history.contains(screen) ? AnyView(HistoryView(debugScreen: screen))
                                                         : AnyView(ExercisesView(debugScreen: screen))
            let host = UIHostingController(rootView: root.modelContainer(container).environment(session)
                .preferredColorScheme(.dark).accentPalette(.indigo))
            let w = UIWindow(windowScene: scene)
            w.rootViewController = host
            w.windowLevel = .normal + 1
            w.makeKeyAndVisible()
            window = w
        }
    }
}

/// `-gymlogFrameStats YES`: an almost invisible button on the left edge. Each tap publishes the frame counts since the
/// last tap as its accessibility value and starts a new count, so a UI test can measure one gesture on any screen
/// without reading anything while the screen moves.
struct FrameProbe: View {
    let id: String
    @State private var value = ""

    var body: some View {
        if FrameStats.enabled {
            Button {
                value = FrameStats.shared.text
                FrameStats.shared.reset()
                FrameStats.shared.swipeActive = true // marks each slow frame for Instruments (Points of Interest)
            } label: { Color.white.opacity(0.02).frame(width: 18, height: 44) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("frameProbe-\(id)")
                .accessibilityValue(value)
        }
    }
}
#endif
