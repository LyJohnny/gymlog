import Foundation
import SwiftData

public struct ImportSummary: Equatable, Sendable {
    public var workouts = 0
    public var sets = 0
    public var exercises = 0
    public var templates = 0
    /// Workouts already in the store (matched on start time to the whole second).
    public var skipped = 0
    /// CSV rows dropped because they had no exercise name.
    public var skippedRows = 0
    public init() {}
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

    /// Import match key: the start second. Two real workouts cannot start in the same second, and leaving the name
    /// out means a renamed workout still matches.
    var importKey: Int64 { Int64(startedAt.timeIntervalSince1970.rounded(.down)) }
}

/// Imports Strong's classic CSV export (comma separated, lb, columns read by header name). Idempotent: a workout whose
/// start second is already in the store is skipped.
///
/// Known limitation: the CSV has local wall-clock times with no zone. Re-importing after the device's time zone
/// changed shifts every start, so those workouts no longer match and are added again. Not solved on purpose.
public enum StrongCSVImporter {
    /// Imports on a background ModelContext. `progress` (0...1) is called off the main thread.
    public static func importCSV(_ text: String, into container: ModelContainer, timeZone: TimeZone = .current,
                                 progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            return try run(text, context: context, timeZone: timeZone, progress: progress)
        }.value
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
        let name: String
        var blocks: [Block] = []
        var key: String { blocks.map(\.name).joined(separator: "\n") }
    }

    /// Synchronous import into `context` (used by `importCSV` and tests). Saves in batches, then runs the PR pass.
    public static func run(_ text: String, context: ModelContext, timeZone: TimeZone = .current,
                           progress: (Double) -> Void = { _ in }) throws -> ImportSummary {
        try run(text, context: context, timeZone: timeZone, interruptAfter: nil, progress: progress)
    }

    /// `interruptAfter` (tests only) saves and throws `CancellationError` once that many workouts were added,
    /// standing in for the app being killed mid-import.
    static func run(_ text: String, context: ModelContext, timeZone: TimeZone, interruptAfter: Int?,
                    progress: (Double) -> Void = { _ in }) throws -> ImportSummary {
        let rows = CSV.parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard let header = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces) }) else {
            throw StrongCSVError.unsupportedLayout("the file is empty")
        }
        if header.count == 1, header[0].contains(";") {
            throw StrongCSVError.unsupportedLayout("semicolon-separated (metric) exports are not supported")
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
        func number(_ row: Row, _ column: String) -> Double? { Double(value(row, column)) }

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
                groups.append(Group(date: date, name: name))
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
        let storedByKey = Dictionary(stored.map { ($0.importKey, $0) }, uniquingKeysWith: { a, _ in a })
        let namesBefore = Set(stored.map(\.name))
        var exercises = Dictionary(try context.fetch(FetchDescriptor<Exercise>()).map { ($0.name.lowercased(), $0) },
                                   uniquingKeysWith: { a, _ in a })
        var newGroups: [Group] = []
        for g in groups {
            guard let match = storedByKey[Int64(g.date.timeIntervalSince1970.rounded(.down))] else {
                newGroups.append(g)
                continue
            }
            summary.skipped += 1
            let entries = match.sortedEntries
            guard entries.count == g.blocks.count else { continue }
            for (block, entry) in zip(g.blocks, entries) {
                if let e = entry.exercise, exercises[block.name.lowercased()] == nil { exercises[block.name.lowercased()] = e }
            }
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
        for g in newGroups where !namesBefore.contains(g.name) {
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
        for (i, g) in newGroups.enumerated() {
            let first = g.blocks[0].rows[0]
            let duration = ValueLimits.valid(Fmt.parseStrongDuration(value(first, "Duration")), ValueLimits.duration) ?? 0
            let notes = g.blocks.lazy.flatMap(\.rows).map { value($0, "Workout Notes") }.first { !$0.isEmpty } ?? ""
            let workout = Workout(name: g.name, startedAt: g.date, endedAt: g.date.addingTimeInterval(duration),
                                  notes: unescape(notes), templateID: templateIDByKey[g.key])
            context.insert(workout)
            for (order, block) in g.blocks.enumerated() {
                let exNotes = block.rows.lazy.map { value($0, "Notes") }.first { !$0.isEmpty } ?? ""
                let entry = WorkoutExercise(order: order, exercise: exercise(block.name), notes: unescape(exNotes))
                workout.entries.append(entry)
                for s in parseSets(block.rows, value: value, number: number) {
                    entry.sets.append(SetEntry(order: entry.sets.count, type: s.type, weight: s.weight, reps: s.reps,
                                               distance: s.distance, seconds: s.seconds, rpe: s.rpe,
                                               completedAt: g.date, restSeconds: s.rest))
                    summary.sets += 1
                }
            }
            summary.workouts += 1
            if summary.workouts % 100 == 0 {
                try context.save()
                progress(0.9 * Double(i + 1) / Double(newGroups.count))
            }
            if let interruptAfter, summary.workouts >= interruptAfter {
                try context.save()
                throw CancellationError()
            }
        }
        try context.save()
        progress(0.9)

        // 6. PR flags in one chronological pass.
        try Stats.recomputePRs(in: context)
        progress(1)
        return summary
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

/// Writes finished workouts in Strong's classic CSV layout (re-importable by `StrongCSVImporter`).
public enum StrongCSVExporter {
    public static func export(context: ModelContext, timeZone: TimeZone = .current) throws -> String {
        let workouts = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)]))
        return export(workouts, timeZone: timeZone)
    }

    public static func export(_ workouts: [Workout], timeZone: TimeZone = .current) -> String {
        let df = StrongColumns.dateFormatter(timeZone)
        func num(_ d: Double?) -> String { d.map { String($0) } ?? "" }
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: "\\n") }
        var lines = [StrongColumns.all.joined(separator: ",")]
        for w in workouts {
            let base = [df.string(from: w.startedAt), CSV.escape(w.name, force: true), Fmt.duration(w.duration())]
            var workoutNotes = w.notes
            for entry in w.sortedEntries {
                let exName = CSV.escape(entry.exercise?.name ?? "Unknown", force: true)
                var notes = entry.notes
                var number = 0
                for set in entry.sortedSets {
                    let order: String
                    if let letter = set.type.letter { order = letter } else { number += 1; order = String(number) }
                    lines.append((base + [exName, order, num(set.weight), num(set.reps.map(Double.init)),
                                          num(set.distance ?? 0), num(set.seconds ?? 0),
                                          CSV.escape(esc(notes), force: true), CSV.escape(esc(workoutNotes), force: true),
                                          num(set.rpe)]).joined(separator: ","))
                    notes = ""; workoutNotes = ""
                    if set.restSeconds > 0 {
                        lines.append((base + [exName, StrongColumns.restTimer, "0", "0.0", "0", num(Double(set.restSeconds)),
                                              "", "", ""]).joined(separator: ","))
                    }
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
