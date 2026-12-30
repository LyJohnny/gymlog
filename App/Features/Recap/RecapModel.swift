import GymCore
import SwiftData
import SwiftUI

/// The moment recaps count as "now". DEBUG: `-gymlogNow 2026-11-27` pins it (screenshots and UI tests).
enum RecapClock {
    static func now() -> Date {
        #if DEBUG
        if let pinned = debugDate("gymlogNow") { return pinned }
        #endif
        return Date()
    }

    #if DEBUG
    /// 9 PM on the day given as "yyyy-MM-dd".
    static func debugDate(_ key: String) -> Date? {
        guard let text = UserDefaults.standard.string(forKey: key) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH"
        return f.date(from: text + " 21")
    }
    #endif
}

#if DEBUG
/// `-gymlogScreen recapWeek|recapMonth|recapYear|recapEmpty` opens the Recap sheet; `-gymlogRecapDate 2026-10-15` picks
/// the period, `-gymlogRecapPage 0...5` the page of the year. `-gymlogRecapFail YES`: that period fails to load once.
/// `-gymlogRecapShareOut <path>` also writes the share picture there.
enum RecapDebug {
    static var kind: RecapKind? {
        switch UserDefaults.standard.string(forKey: "gymlogScreen") {
        case "recapWeek", "recapEmpty": .week
        case "recapMonth": .month
        case "recapYear": .year
        default: nil
        }
    }
    static var page: Int { UserDefaults.standard.integer(forKey: "gymlogRecapPage") }
    static var failsNext = UserDefaults.standard.bool(forKey: "gymlogRecapFail")
}
#endif

/// Recaps worked out so far, kept in memory and dropped whenever anything is saved.
@MainActor @Observable
final class RecapStore {
    static let shared = RecapStore()

    enum Entry: Equatable { case loaded(Recap), failed }

    private(set) var entries: [RecapPeriod: Entry] = [:]
    /// Goes up when the results are dropped: visible pages load again.
    private(set) var version = 0
    /// Start of the first and of the newest finished workout.
    private(set) var first: Date?
    private(set) var newest: Date?
    @ObservationIgnored private var day: Date?
    @ObservationIgnored private var busy = false

    private init() {
        NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reset() }
        }
    }

    func reset() {
        entries = [:]
        version += 1
    }

    /// Reads which periods there are. A new day also drops the results ("this week" moved on).
    func prepare(_ context: ModelContext, now: Date) {
        let today = Stats.calendar.startOfDay(for: now)
        if today != day {
            if day != nil { reset() }
            day = today
        }
        func edge(_ order: SortOrder) -> Date? {
            var fetch = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil && $0.startedAt <= now },
                                                 sortBy: [SortDescriptor(\.startedAt, order: order)])
            fetch.fetchLimit = 1
            return (try? context.fetch(fetch))?.first?.startedAt
        }
        let (oldest, latest) = (edge(.forward), edge(.reverse))
        if first != oldest { first = oldest }
        if newest != latest { newest = latest }
    }

    /// One at a time: every load copies the store file. A page swiped past before its turn asks for nothing.
    func load(_ period: RecapPeriod, container: ModelContainer, now: Date) async {
        while busy {
            try? await Task.sleep(for: .milliseconds(20))
            if Task.isCancelled { return }
        }
        guard entries[period] == nil else { return }
        busy = true
        defer { busy = false }
        let started = version
        let result: Entry
        do { result = .loaded(try await Self.compute(period, container: container, now: now)) } catch {
            NSLog("[recap] \(error)")
            result = .failed
        }
        if started == version { entries[period] = result }
    }

    func retry(_ period: RecapPeriod, container: ModelContainer, now: Date) async {
        entries[period] = nil
        await load(period, container: container, now: now)
    }

    private static func compute(_ period: RecapPeriod, container: ModelContainer, now: Date) async throws -> Recap {
        #if DEBUG
        let start = Date()
        defer { NSLog("[recap] \(period.title(now: now)): \(Int(Date().timeIntervalSince(start) * 1000)) ms") }
        if RecapDebug.failsNext, period.kind == RecapDebug.kind,
           period == .containing(RecapClock.debugDate("gymlogRecapDate") ?? now, kind: period.kind) {
            RecapDebug.failsNext = false
            throw CocoaError(.fileReadUnknown)
        }
        #endif
        return try await RecapStats.load(container: container, period: period, now: now) { MuscleDiagram.muscles($0) }
    }
}

/// Wording and numbers shared by the recap screens.
enum RecapText {
    static func days(_ n: Int) -> String { n == 1 ? "gym day" : "gym days" }
    static func pounds(_ v: Double) -> String { "\(Fmt.weight(v.rounded())) lb" }

    /// "+1,250 lb", "−8 sets", "same".
    static func change(_ delta: Double, _ unit: String) -> String {
        let v = delta.rounded()
        return v == 0 ? "Same" : "\(v > 0 ? "+" : "−")\(Fmt.weight(abs(v)))\(unit.isEmpty ? "" : " " + unit)"
    }

    /// What the numbers are compared with: "vs this point last month" while it runs, then "vs October".
    static func versus(_ period: RecapPeriod, now: Date) -> String {
        if period.isRunning(now: now) { return "vs this point last \(period.kind.rawValue)" }
        switch period.kind {
        case .week: return "vs the week before"
        case .month: return "vs \(format(period.previous().interval.start, "MMMM"))"
        case .year: return "vs \(period.previous().title(now: now))"
        }
    }

    /// "See the week of Dec 7", "See November 2026", "See 2025".
    static func jump(_ period: RecapPeriod, now: Date) -> String {
        guard period.kind == .week else { return "See \(period.title(now: now))" }
        let sameYear = Stats.calendar.isDate(period.interval.start, equalTo: now, toGranularity: .year)
        return "See the week of \(format(period.interval.start, sameYear ? "MMM d" : "MMM d, yyyy"))"
    }

    /// "Most: legs. Not trained: back, core."
    static func coverage(_ parts: [BodyPartCount]) -> String {
        guard let most = parts.first, most.sets > 0 else { return "No sets recorded." }
        let none = parts.filter { $0.sets == 0 }.map { $0.bodyPart.displayName.lowercased() }
        return "Most: \(most.bodyPart.displayName.lowercased()). "
            + (none.isEmpty ? "Every body part trained." : "Not trained: \(none.joined(separator: ", ")).")
    }

    /// "45 lb × 12 → 60 lb × 12", two sets as History writes them.
    static func sets(_ lift: LiftChange) -> String {
        func text(_ set: LiftSet) -> String { Fmt.set(weight: set.weight, reps: set.reps).timesSign }
        return "\(text(lift.from)) → \(text(lift.to))"
    }

    /// "+15 lb", "Same weight, +4 reps".
    static func gain(_ lift: LiftChange) -> String {
        let weight = lift.to.weight - lift.from.weight
        return weight > 0 ? "+\(Fmt.weight(weight)) lb" : "Same weight, +\(HistoryFmt.plural(lift.to.reps - lift.from.reps, "rep"))"
    }

    static func format(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = format
        return f.string(from: date)
    }
}
