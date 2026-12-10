import GymCore
import SwiftData
import SwiftUI

/// Formatting helpers shared by History and Exercises.
enum HistoryFmt {
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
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
    /// "Tue, Nov 24, 2026, 6:05 PM"
    static func dateTime(_ d: Date) -> String { dateTime.string(from: d) }
    /// "11/24/26" style short date for chart/records rows ("Nov 24, 26")
    static func short(_ d: Date) -> String { shortDate.string(from: d) }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

/// "1", "W", "D", "F" set marker coloured like the active-workout screen.
struct SetMarker: View {
    let set: SetEntry
    let number: Int

    var body: some View {
        Text(set.type.letter ?? "\(number)")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 28)
    }

    private var color: Color {
        switch set.type {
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
            configuration.icon.font(.system(size: 8))
            configuration.title.font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(Color(hex: 0xFFC233))
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Color(hex: 0x3A3220), in: RoundedRectangle(cornerRadius: 4))
    }
}

/// Write actions on a finished workout (not the active one, which goes through WorkoutSession).
enum HistoryActions {
    /// Recomputes PR flags across all history (after an edit or delete changes what came first).
    static func recomputePRs(_ context: ModelContext) {
        do { try Stats.recomputePRs(in: context) } catch { assertionFailure("PR recompute failed: \(error)") }
    }

    static func delete(_ workout: Workout, context: ModelContext) {
        context.delete(workout)
        try? context.save()
        recomputePRs(context)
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
        try? context.save()
        return template
    }

    enum PerformResult { case started, busy }

    /// Starts the workout's template again, or (template gone) an empty workout with the same exercises.
    @MainActor
    static func performAgain(_ workout: Workout, session: WorkoutSession, context: ModelContext) -> PerformResult {
        guard session.activeWorkout == nil else { return .busy }
        if let id = workout.templateID {
            var d = FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            if let template = try? context.fetch(d).first {
                session.start(template: template)
                return .started
            }
        }
        session.startEmpty()
        for entry in workout.sortedEntries {
            if let exercise = entry.exercise { session.addExercise(exercise) }
        }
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
        let history = ["history", "historyDetail", "historyEdit", "calendar", "historyJump"]
        let exercises = ["exercises", "exerciseAbout", "exerciseHistory", "exerciseCharts", "exerciseRecords", "exerciseEmpty"]
        guard history.contains(screen) || exercises.contains(screen) else { return }
        started = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let container = try? GymStore.makeContainer() else { return }
            let session = WorkoutSession(context: container.mainContext)
            let root: AnyView = history.contains(screen) ? AnyView(HistoryView(debugScreen: screen))
                                                         : AnyView(ExercisesView(debugScreen: screen))
            let host = UIHostingController(rootView: root.modelContainer(container).environment(session)
                .preferredColorScheme(.dark).tint(Theme.accent))
            let w = UIWindow(windowScene: scene)
            w.rootViewController = host
            w.windowLevel = .normal + 1
            w.makeKeyAndVisible()
            window = w
        }
    }
}
#endif
