import Foundation
import SwiftData

public struct ImportSummary: Equatable, Sendable {
    public var workouts = 0
    public var sets = 0
    public var exercises = 0
    public var templates = 0
    /// Workouts already in the store.
    public var skipped = 0
    /// Workouts not added because GymLog logged exactly the same sets at the same time.
    public var covered = 0
    /// CSV rows dropped because they had no exercise name.
    public var skippedRows = 0
    /// The newest `Date` text in the file (local time, sorts as text).
    var newestDate = ""
    public init() {}

    /// For the person who imported: "Added 9 workouts, skipped 1,349 already imported".
    public var text: String {
        func count(_ n: Int, _ noun: String) -> String { "\(Fmt.weight(Double(n))) \(noun)\(n == 1 ? "" : "s")" }
        return "Added \(count(workouts, "workout")), skipped \(Fmt.weight(Double(skipped))) already imported"
            + (covered > 0 ? " and \(Fmt.weight(Double(covered))) also logged in GymLog" : "")
            + (skippedRows > 0 ? ", ignored \(count(skippedRows, "unreadable row"))" : "")
    }
}

public enum StrongCSVError: LocalizedError, Equatable {
    case unsupportedLayout(String)
    case badRow(line: Int, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedLayout(let why): "Unsupported Strong export layout: \(why)"
        case .badRow(let line, let reason): "Can't read line \(line) of the CSV: \(reason)"
        }
    }
}

enum StrongColumns {
    static let all = ["Date", "Workout Name", "Duration", "Exercise Name", "Set Order", "Weight", "Reps",
                      "Distance", "Seconds", "Notes", "Workout Notes", "RPE"]
    static let restTimer = "Rest Timer"

    static func dateFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }
}

extension Workout {
    /// `date` without its fractional second. New workouts should start on a whole second so a re-import of our own
    /// export (which writes whole seconds) matches them.
    public static func wholeSecond(_ date: Date = Date()) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// The start second. Two real workouts cannot start in the same second.
    var importKey: Int64 { Int64(startedAt.timeIntervalSince1970.rounded(.down)) }
}

/// Imports Strong's classic CSV export (comma separated, lb, columns read by header name). Idempotent: a workout
/// already in the store is skipped, in whatever time zone it was imported.
///
/// The CSV has local wall-clock times with no zone, so the same row gives another instant when the phone's zone
/// changed in between. A row is the same workout as a stored one (`matches`) when
/// 1. the sets are the same and the starts are equal, or differ by what two time zones can differ by, to the second;
/// 2. or the start is equal in the zone its neighbours in the file matched in (a workout edited after the import).
/// A workout is also left out when GymLog itself logged exactly the same sets at the same time (both apps running at
/// once). With any difference it is added: a double he can see and delete is better than a workout silently missing.
public enum StrongCSVImporter {
    /// Up to this many new workouts are added through the main context.
    static let smallImport = 100

    /// Imports off the main thread. A few new workouts are added as `addSafely` does; a whole history (a first import)
    /// is written by a background context. `progress` (0...1) is called off the main thread.
    /// `weightUnit`: what the file's Weight column is in. Strong writes the app's unit with no unit column, so a kg user's
    /// export holds kg; stored weights are always lb.
    public static func importCSV(_ text: String, into container: ModelContainer, timeZone: TimeZone = .current,
                                 weightUnit: WeightUnit = .lb,
                                 progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary {
        try await oneAtATime {
            if let summary = try await addSafely(text, into: container, timeZone: timeZone, weightUnit: weightUnit,
                                                 limit: smallImport, progress: progress) {
                return summary
            }
            return try await Task.detached(priority: .userInitiated) {
                let context = ModelContext(container)
                context.autosaveEnabled = false
                return try run(text, context: context, timeZone: timeZone, weightUnit: weightUnit, progress: progress)
            }.value
        }
    }

    @MainActor private static var last: Task<Void, Never>?
    /// Two imports at once would each miss what the other is adding.
    @MainActor static func oneAtATime<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = last
        let task = Task.detached {
            await previous?.value
            return try await work()
        }
        last = Task { _ = await task.result }
        return try await task.value
    }

    struct Busy: LocalizedError {
        var errorDescription: String? { "Your data was being changed at the same time, so nothing was imported. Try again." }
    }

    /// Adds the new workouts without ever undoing an edit he makes meanwhile. A save writes whole rows, so a background
    /// context that read an exercise before he renamed it would write the old name back. Therefore the import is only
    /// rehearsed in the background; the result (new rows, changed PR flags) is then written in one short save by the
    /// main context, where all his edits happen, and only if nothing was saved or changed since the rehearsal began.
    /// Otherwise it is rehearsed again. Nil when more than `limit` workouts are new (nothing was written).
    static func addSafely(_ text: String, into container: ModelContainer, timeZone: TimeZone, weightUnit: WeightUnit = .lb,
                          update: Update? = nil, limit: Int = .max, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary? {
        for _ in 0..<10 {
            let watch = SaveWatch(container)
            let plan = try await Task.detached(priority: .userInitiated) {
                try rehearse(text, container: container, timeZone: timeZone, weightUnit: weightUnit, update: update, limit: limit,
                             progress: progress)
            }.value
            guard plan.summary.workouts <= limit else { return nil }
            if plan.summary.workouts == 0 { return plan.summary }
            let written = try await MainActor.run {
                guard !container.mainContext.hasChanges, !watch.sawSave else { return false }
                try plan.write(to: container.mainContext)
                return true
            }
            if written { return plan.summary }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw Busy()
    }

    /// Notices every save to the container's store.
    private final class SaveWatch: @unchecked Sendable {
        private let lock = NSLock()
        private var saved = false
        private var token: NSObjectProtocol?
        var sawSave: Bool { lock.withLock { saved } }

        init(_ container: ModelContainer) {
            token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self, weak container] note in
                guard let self, (note.object as? ModelContext)?.container === container else { return }
                self.lock.withLock { self.saved = true }
            }
        }
        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }

    /// What an import adds and changes, as plain values.
    private struct Plan: Sendable {
        struct Flags: Sendable { let weight, oneRM, volume, reps: Bool }
        var summary: ImportSummary
        var added = BackupPayload()
        /// By `id`, not `persistentModelID`: one read from a copy of the store finds nothing in the store.
        var flags: [UUID: Flags] = [:]
        var templateDates: [UUID: Date] = [:]

        /// One save: everything or nothing.
        func write(to context: ModelContext) throws {
            do {
                let exercises = try BackupRestore.addExercises(added.exercises, context: context)
                BackupRestore.restoreTemplates(added.templates, exercises: exercises, context: context)
                for workout in added.workouts { BackupRestore.restoreWorkout(workout, exercises: exercises, context: context) }
                // Fetched, not `model(for:)`, which hands out a model that crashes when its row is gone.
                let sets = Array(flags.keys), templates = Array(templateDates.keys)
                for set in try context.fetch(FetchDescriptor<SetEntry>(predicate: #Predicate { sets.contains($0.id) })) {
                    guard let f = flags[set.id] else { continue }
                    set.isWeightPR = f.weight
                    set.isOneRMPR = f.oneRM
                    set.isVolumePR = f.volume
                    set.isRepPR = f.reps
                }
                for template in try context.fetch(FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { templates.contains($0.id) })) {
                    if let date = templateDates[template.id] { template.lastPerformedAt = date }
                }
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    /// The whole import in a context that is thrown away unsaved, on a copy of the store: he can delete anything
    /// meanwhile.
    private static func rehearse(_ text: String, container: ModelContainer, timeZone: TimeZone, weightUnit: WeightUnit,
                                 update: Update?, limit: Int,
                                 progress: (Double) -> Void) throws -> Plan {
        try BackupExport.withCopy(of: container) { context in
            context.autosaveEnabled = false
            var plan = Plan(summary: try run(text, context: context, timeZone: timeZone, weightUnit: weightUnit, update: update,
                                                  rehearsalLimit: limit, progress: progress))
            guard (1...limit).contains(plan.summary.workouts) else { return plan }
            for model in context.insertedModelsArray {
                if let e = model as? Exercise { plan.added.exercises.append(BackupExport.item(e)) }
                if let t = model as? WorkoutTemplate { plan.added.templates.append(BackupExport.item(t)) }
                if let w = model as? Workout { plan.added.workouts.append(BackupExport.item(w)) }
            }
            plan.added.workouts.sort { $0.startedAt < $1.startedAt }
            // Not the new ones, which are in here too (they have no store yet).
            for model in context.changedModelsArray where model.persistentModelID.storeIdentifier != nil {
                if let s = model as? SetEntry {
                    plan.flags[s.id] = .init(weight: s.isWeightPR, oneRM: s.isOneRMPR, volume: s.isVolumePR, reps: s.isRepPR)
                }
                if let t = model as? WorkoutTemplate, let date = t.lastPerformedAt { plan.templateDates[t.id] = date }
            }
            return plan
        }
    }

    @TaskLocal static var afterFetch: (@Sendable () -> Void)?

    /// Adding only what is new in a later version of a file imported before (`BundledImport`).
    struct Update {
        /// `Date` text of the newest row of the earlier version: rows up to it are matched, never added.
        let after: String
        /// Only count what would be added.
        var dryRun = false
        /// Tests only: called after the workouts were fetched, before anything in them is read.
        let afterFetch = StrongCSVImporter.afterFetch
        /// Nothing of the earlier version is in the store: it was deleted on purpose, or never imported.
        struct HistoryGone: Error {}
    }

    private struct Row {
        let line: Int
        let fields: [String]
    }

    /// One exercise entry: a run of consecutive rows with the same exercise name. The same exercise done again later
    /// in the workout (or right after, when the set numbers restart at 1) is a separate block.
    private struct Block {
        let name: String
        var rows: [Row] = []
        var hasNumberedSet = false
    }

    private struct Group {
        let date: Date
        let dateText: String
        /// The written time as if it were UTC, in seconds.
        let wall: Int64
        let name: String
        var blocks: [Block] = []
        var second: Int64 { Int64(date.timeIntervalSince1970.rounded(.down)) }
        var key: String { blocks.map(\.name).joined(separator: "\n") }
    }

    /// Synchronous import into `context` (used by `importCSV` and tests). Saves in batches, then runs the PR pass.
    public static func run(_ text: String, context: ModelContext, timeZone: TimeZone = .current, weightUnit: WeightUnit = .lb,
                           progress: (Double) -> Void = { _ in }) throws -> ImportSummary {
        try run(text, context: context, timeZone: timeZone, weightUnit: weightUnit, interruptAfter: nil, progress: progress)
    }

    /// `interruptAfter` (tests only) saves and throws `CancellationError` once that many workouts were added,
    /// standing in for the app being killed mid-import. With `rehearsalLimit` nothing is saved, and with more new
    /// workouts than that they are only counted.
    static func run(_ text: String, context: ModelContext, timeZone: TimeZone, weightUnit: WeightUnit = .lb,
                    interruptAfter: Int? = nil, update: Update? = nil, rehearsalLimit: Int? = nil,
                    progress: (Double) -> Void = { _ in }) throws -> ImportSummary {
        let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var rows = CSV.parse(body)
        // Phones set to a decimal comma export with semicolons ("Weight" 92,5): same columns, comma as the decimal point.
        let semicolons = rows.first.map { $0.count == 1 && $0[0].contains(";") } ?? false
        if semicolons { rows = CSV.parse(body, separator: ";") }
        guard let header = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces) }) else {
            throw StrongCSVError.unsupportedLayout("the file is empty")
        }
        if let odd = header.first(where: { $0.hasPrefix("Weight ") || $0.hasPrefix("Distance ") }) {
            throw StrongCSVError.unsupportedLayout("column \"\(odd)\" (unit columns) is not supported")
        }
        let missing = StrongColumns.all.filter { $0 != "RPE" && !header.contains($0) }
        guard missing.isEmpty else {
            throw StrongCSVError.unsupportedLayout("missing column(s) \(missing.joined(separator: ", "))")
        }
        let index = Dictionary(header.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        func value(_ row: Row, _ column: String) -> String {
            guard let i = index[column], i < row.fields.count else { return "" }
            return row.fields[i].trimmingCharacters(in: .whitespaces)
        }
        func number(_ row: Row, _ column: String) -> Double? {
            let text = value(row, column)
            guard let n = Double(semicolons ? text.replacingOccurrences(of: ",", with: ".") : text) else { return nil }
            return column == "Weight" ? weightUnit.pounds(n) : n // stored in lb
        }

        func duration(_ g: Group) -> TimeInterval {
            ValueLimits.valid(Fmt.parseStrongDuration(value(g.blocks[0].rows[0], "Duration")), ValueLimits.duration) ?? 0
        }

        var summary = ImportSummary()

        // 1. Group rows into workouts (Date + trimmed name) and exercise blocks, preserving order.
        let dateFormatter = StrongColumns.dateFormatter(timeZone)
        let wallClock = StrongColumns.dateFormatter(TimeZone(identifier: "UTC")!)
        var groups: [Group] = []
        var groupIndex: [String: Int] = [:]
        for (offset, fields) in rows.dropFirst().enumerated() {
            if fields.allSatisfy({ $0.isEmpty }) { continue }
            let row = Row(line: offset + 2, fields: fields)
            let exerciseName = value(row, "Exercise Name")
            guard !exerciseName.isEmpty else { summary.skippedRows += 1; continue }
            let dateText = value(row, "Date")
            guard let date = parseDate(dateText, dateFormatter, wallClock: wallClock, timeZone: timeZone) else {
                throw StrongCSVError.badRow(line: row.line, reason: "date \"\(dateText)\" is not yyyy-MM-dd HH:mm:ss")
            }
            let rawName = value(row, "Workout Name")
            let name = rawName.isEmpty ? "Workout" : rawName
            let key = "\(dateText)|\(name)"
            let gi = groupIndex[key] ?? {
                let wall = wallClock.date(from: dateText) ?? date
                groups.append(Group(date: date, dateText: dateText, wall: Int64(wall.timeIntervalSince1970), name: name))
                summary.newestDate = max(summary.newestDate, dateText)
                groupIndex[key] = groups.count - 1
                return groups.count - 1
            }()
            let order = value(row, "Set Order")
            let last = groups[gi].blocks.last
            if order == StrongColumns.restTimer {
                // Rest belongs to the set just before it; a rest row with no set before it means nothing.
                if last?.name == exerciseName { groups[gi].blocks[groups[gi].blocks.count - 1].rows.append(row) }
                continue
            }
            if last?.name != exerciseName || (order == "1" && last?.hasNumberedSet == true) {
                groups[gi].blocks.append(Block(name: exerciseName))
            }
            let bi = groups[gi].blocks.count - 1
            groups[gi].blocks[bi].rows.append(row)
            if Int(order) != nil { groups[gi].blocks[bi].hasNumberedSet = true }
        }

        // 2. Which workouts are new. Matched ones also tell us which stored exercise each CSV name became, so a
        //    renamed exercise keeps being used (by identity) instead of the old name creating a duplicate.
        let stored = try context.fetch(FetchDescriptor<Workout>())
        update?.afterFetch?()
        let namesBefore = Set(stored.map(\.name))
        var exercises = Dictionary(try context.fetch(FetchDescriptor<Exercise>()).map { ($0.name.lowercased(), $0) },
                                   uniquingKeysWith: { a, _ in a })
        let setsOf = groups.map { g in g.blocks.map { parseSets($0.rows, value: value, number: number) } }
        let matched = matches(groups, sets: setsOf, stored: stored)
        for (gi, match) in matched {
            let entries = match.sortedEntries
            guard entries.count == groups[gi].blocks.count else { continue }
            for (block, entry) in zip(groups[gi].blocks, entries) {
                if let e = entry.exercise, exercises[block.name.lowercased()] == nil { exercises[block.name.lowercased()] = e }
            }
        }
        if let update, !matched.keys.contains(where: { groups[$0].dateText <= update.after }) { throw Update.HistoryGone() }
        let claimed = Set(matched.values.map(\.persistentModelID))
        let loggedHere = stored.filter { !claimed.contains($0.persistentModelID) && wasLoggedHere($0) }
        var newGroups: [(group: Group, sets: [[ParsedSet]])] = []
        for (gi, g) in groups.enumerated() {
            if matched[gi] != nil {
                summary.skipped += 1
            } else if let update, g.dateText <= update.after {
                continue // in the earlier version and no longer in the store: he deleted it
            } else if isCovered(g, sets: setsOf[gi], end: g.date.addingTimeInterval(duration(g)), by: loggedHere, exercises: exercises) {
                summary.covered += 1
            } else {
                newGroups.append((g, setsOf[gi]))
            }
        }
        if update?.dryRun == true || newGroups.count > rehearsalLimit ?? .max {
            summary.workouts = newGroups.count
            return summary
        }

        // 3. Exercises (existing + created on the fly).
        func exercise(_ name: String) -> Exercise {
            if let e = exercises[name.lowercased()] { return e }
            let e = Exercise(name: name, category: ExerciseLibrary.category(for: name), bodyPart: ExerciseLibrary.bodyPart(for: name))
            e.libraryKey = ExerciseLibrary.item(named: name)?.name
            context.insert(e)
            exercises[name.lowercased()] = e
            summary.exercises += 1
            return e
        }

        // 4. Templates, only for workout names new to the store (so a template he deleted, or one whose exercise he
        //    renamed, is never rebuilt): newest workout per name; one template per distinct exercise list (newest
        //    wins); skip lists an existing template already covers.
        let existingTemplates = try context.fetch(FetchDescriptor<WorkoutTemplate>())
        var templateIDByKey: [String: UUID] = [:]
        for t in existingTemplates {
            let key = t.sortedExercises.compactMap { $0.exercise?.name }.joined(separator: "\n")
            if templateIDByKey[key] == nil { templateIDByKey[key] = t.id }
        }
        var newestByName: [String: Group] = [:]
        for (g, _) in newGroups where !namesBefore.contains(g.name) {
            if let cur = newestByName[g.name], cur.date >= g.date { continue }
            newestByName[g.name] = g
        }
        var newestByKey: [String: Group] = [:]
        for g in newestByName.values {
            if let cur = newestByKey[g.key], cur.date >= g.date { continue }
            newestByKey[g.key] = g
        }
        let templateGroups = newestByKey.filter { templateIDByKey[$0.key] == nil }.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        for (i, g) in templateGroups.enumerated() {
            let template = WorkoutTemplate(name: g.name, sortOrder: existingTemplates.count + i, lastPerformedAt: g.date)
            context.insert(template)
            for (order, block) in g.blocks.enumerated() {
                let te = TemplateExercise(order: order, exercise: exercise(block.name))
                template.exercises.append(te)
                for s in parseSets(block.rows, value: value, number: number) {
                    te.sets.append(TemplateSet(order: te.sets.count, type: s.type, weight: s.weight, reps: s.reps,
                                               seconds: s.seconds, restSeconds: s.rest))
                }
            }
            templateIDByKey[g.key] = template.id
            summary.templates += 1
        }

        // 5. New workouts.
        let templateByID = Dictionary(existingTemplates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (i, (g, sets)) in newGroups.enumerated() {
            let notes = g.blocks.lazy.flatMap(\.rows).map { value($0, "Workout Notes") }.first { !$0.isEmpty } ?? ""
            let workout = Workout(name: g.name, startedAt: g.date, endedAt: g.date.addingTimeInterval(duration(g)),
                                  notes: unescape(notes), templateID: templateIDByKey[g.key], timeZoneID: timeZone.identifier)
            context.insert(workout)
            if let template = workout.templateID.flatMap({ templateByID[$0] }), (template.lastPerformedAt ?? .distantPast) < g.date {
                template.lastPerformedAt = g.date
            }
            for (order, block) in g.blocks.enumerated() {
                let exNotes = block.rows.lazy.map { value($0, "Notes") }.first { !$0.isEmpty } ?? ""
                let entry = WorkoutExercise(order: order, exercise: exercise(block.name), notes: unescape(exNotes))
                workout.entries.append(entry)
                for s in sets[order] {
                    entry.sets.append(SetEntry(order: entry.sets.count, type: s.type, weight: s.weight, reps: s.reps,
                                               distance: s.distance, seconds: s.seconds, rpe: s.rpe,
                                               completedAt: g.date, restSeconds: s.rest))
                    summary.sets += 1
                }
            }
            summary.workouts += 1
            if rehearsalLimit == nil, summary.workouts % 100 == 0 {
                try context.save()
                progress(0.9 * Double(i + 1) / Double(newGroups.count))
            }
            if let interruptAfter, summary.workouts >= interruptAfter {
                try context.save()
                throw CancellationError()
            }
        }
        progress(0.9)

        // 6. PR flags in one chronological pass.
        if rehearsalLimit == nil {
            try context.save()
            try Stats.recomputePRs(in: context)
        } else if summary.workouts > 0 {
            Stats.computePRs(try Stats.finishedWorkouts(in: context))
        }
        progress(1)
        return summary
    }

    /// What two exports of the same workout have in common whatever it was renamed to: type, weight and reps per set.
    private struct SetKey: Equatable {
        let type: SetType, weight: Double?, reps: Int?
        init(_ s: StrongCSVExporter.Values) { type = s.type; weight = s.weight; reps = s.reps }
        init(_ s: ParsedSet) { type = s.type; weight = s.weight; reps = s.reps }
    }

    /// Which stored workout each row group is (by index in `groups`); a stored one is used once.
    private static func matches(_ groups: [Group], sets: [[[ParsedSet]]], stored: [Workout]) -> [Int: Workout] {
        let bySecond = Dictionary(grouping: stored, by: \.importKey)
        var claimed = Set<PersistentIdentifier>()
        var result: [Int: Workout] = [:]
        /// Written time minus real time, for each match.
        var offsets: [(wall: Int64, offset: Int64)] = []
        var keys: [PersistentIdentifier: [[SetKey]]] = [:]
        func claim(_ gi: Int, _ workout: Workout) {
            result[gi] = workout
            claimed.insert(workout.persistentModelID)
            offsets.append((groups[gi].wall, groups[gi].wall - workout.importKey))
        }
        func same(_ gi: Int, _ workout: Workout) -> Bool {
            let id = workout.persistentModelID
            guard !claimed.contains(id) else { return false }
            let theirs = keys[id] ?? StrongCSVExporter.blocks(of: workout).map { $0.sets.map { SetKey($0) } }
            keys[id] = theirs
            return theirs == sets[gi].map { $0.map { SetKey($0) } }
        }

        // Same sets, same second.
        for (gi, g) in groups.enumerated() {
            if let w = bySecond[g.second]?.first(where: { same(gi, $0) }) { claim(gi, w) }
        }
        // Same sets, imported in another zone. Offsets are whole quarters of an hour, -12 h to +14 h.
        for (gi, g) in groups.enumerated() where result[gi] == nil {
            for quarter in Int64(-48)...56 {
                guard let w = bySecond[g.wall - quarter * 900]?.first(where: { same(gi, $0) }) else { continue }
                claim(gi, w)
                break
            }
        }
        // Edited since: the start alone, in this zone or the one the rows around it matched in.
        offsets.sort { $0.wall < $1.wall }
        for (gi, g) in groups.enumerated() where result[gi] == nil {
            let next = offsets.partitioningIndex { $0.wall >= g.wall }
            var seconds = [g.second]
            if next > 0 { seconds.append(g.wall - offsets[next - 1].offset) }
            if next < offsets.count { seconds.append(g.wall - offsets[next].offset) }
            for second in seconds {
                guard let w = bySecond[second]?.first(where: { !claimed.contains($0.persistentModelID) }) else { continue }
                result[gi] = w
                claimed.insert(w.persistentModelID)
                break
            }
        }
        return result
    }

    /// Ticked off in GymLog: its sets have their own times (imported ones all carry the workout's start).
    private static func wasLoggedHere(_ workout: Workout) -> Bool {
        workout.entries.contains { $0.sets.contains { $0.completedAt != nil && $0.completedAt != workout.startedAt } }
    }

    /// Whether one GymLog workout that overlaps this one in time has every one of its exercises with exactly its sets.
    private static func isCovered(_ g: Group, sets: [[ParsedSet]], end: Date, by loggedHere: [Workout], exercises: [String: Exercise]) -> Bool {
        loggedHere.contains { workout in
            guard workout.startedAt <= end, (workout.endedAt ?? workout.pausedAt ?? Date()) >= g.date else { return false }
            var entries = workout.sortedEntries
            return zip(g.blocks, sets).allSatisfy { block, sets in
                let known = exercises[block.name.lowercased()]
                guard let i = entries.firstIndex(where: { entry in
                    guard let e = entry.exercise, e === known || e.libraryKey == block.name else { return false }
                    return entry.sortedSets.filter(\.isCompleted).map { SetKey(.init($0)) } == sets.map { SetKey($0) }
                }) else { return false }
                entries.remove(at: i)
                return true
            }
        }
    }

    /// Strong's local time. A time inside a spring-forward gap (it does not exist) becomes the first valid instant
    /// after the gap instead of failing the whole import.
    private static func parseDate(_ text: String, _ formatter: DateFormatter, wallClock: DateFormatter,
                                  timeZone: TimeZone) -> Date? {
        if let date = formatter.date(from: text) { return date }
        guard let wall = wallClock.date(from: text) else { return nil }
        // Read with the offset in force before the gap: lands just past it (e.g. 02:30 -> 03:30 EDT).
        let past = wall.addingTimeInterval(-Double(timeZone.secondsFromGMT(for: wall.addingTimeInterval(-86400))))
        guard let transition = timeZone.nextDaylightSavingTimeTransition(after: past.addingTimeInterval(-86400)),
              transition <= past else { return past }
        return transition
    }

    private struct ParsedSet {
        var type: SetType
        var weight: Double?
        var reps: Int?
        var distance: Double?
        var seconds: Double?
        var rpe: Double?
        var rest = 0
    }

    /// Set rows in order; a "Rest Timer" row sets the rest of the set just before it. Values outside
    /// `ValueLimits` become nil (rest 0).
    private static func parseSets(_ rows: [Row], value: (Row, String) -> String, number: (Row, String) -> Double?) -> [ParsedSet] {
        var sets: [ParsedSet] = []
        for row in rows {
            let order = value(row, "Set Order")
            if order == StrongColumns.restTimer {
                if !sets.isEmpty { sets[sets.count - 1].rest = ValueLimits.valid(number(row, "Seconds"), ValueLimits.rest).map { Int($0) } ?? 0 }
                continue
            }
            let positive: (Double?, ClosedRange<Double>) -> Double? = { ValueLimits.valid($0, $1).flatMap { $0 > 0 ? $0 : nil } }
            sets.append(ParsedSet(
                type: SetType(letter: order) ?? .normal,
                weight: ValueLimits.valid(number(row, "Weight"), ValueLimits.weight),
                reps: ValueLimits.valid(number(row, "Reps"), ValueLimits.reps).map { Int($0) },
                distance: positive(number(row, "Distance"), ValueLimits.distance),
                seconds: positive(number(row, "Seconds"), ValueLimits.seconds),
                rpe: ValueLimits.valid(number(row, "RPE"), ValueLimits.rpe)))
        }
        return sets
    }

    /// Strong writes newlines in notes as a literal backslash-n.
    static func unescape(_ s: String) -> String { s.replacingOccurrences(of: "\\n", with: "\n") }
}

private extension Array {
    /// First index where `predicate` holds, in an array where it is false, then true.
    func partitioningIndex(_ predicate: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if predicate(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}
