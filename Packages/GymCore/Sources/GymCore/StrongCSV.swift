import Foundation
import SwiftData

public struct ImportSummary: Equatable, Sendable {
    public var workouts = 0
    public var sets = 0
    public var exercises = 0
    public var templates = 0
    /// Workouts already in the store (matched on start time + name).
    public var skipped = 0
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

/// Imports Strong's classic CSV export (comma separated, lb, columns read by header name). Idempotent on (start, name).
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

    private struct Group {
        let date: Date
        let name: String
        var rows: [Row] = []
        /// Exercise names in first-appearance order.
        var exerciseNames: [String] = []
        var key: String { exerciseNames.joined(separator: "\n") }
    }

    /// Synchronous import into `context` (used by `importCSV` and tests). Saves in batches, then runs the PR pass.
    public static func run(_ text: String, context: ModelContext, timeZone: TimeZone = .current,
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

        // 1. Group rows into workouts (Date + trimmed name), preserving order.
        let dateFormatter = StrongColumns.dateFormatter(timeZone)
        var groups: [Group] = []
        var groupIndex: [String: Int] = [:]
        for (offset, fields) in rows.dropFirst().enumerated() {
            if fields.allSatisfy({ $0.isEmpty }) { continue }
            let row = Row(line: offset + 2, fields: fields)
            let dateText = value(row, "Date")
            guard let date = dateFormatter.date(from: dateText) else {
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
            groups[gi].rows.append(row)
            let exerciseName = value(row, "Exercise Name")
            if !exerciseName.isEmpty, !groups[gi].exerciseNames.contains(exerciseName) {
                groups[gi].exerciseNames.append(exerciseName)
            }
        }

        var summary = ImportSummary()

        // 2. Exercises (existing + created on the fly).
        var exercises = Dictionary(try context.fetch(FetchDescriptor<Exercise>()).map { ($0.name.lowercased(), $0) },
                                   uniquingKeysWith: { a, _ in a })
        func exercise(_ name: String) -> Exercise {
            if let e = exercises[name.lowercased()] { return e }
            let e = Exercise(name: name, category: ExerciseLibrary.category(for: name), bodyPart: ExerciseLibrary.bodyPart(for: name))
            context.insert(e)
            exercises[name.lowercased()] = e
            summary.exercises += 1
            return e
        }

        // 3. Templates: newest workout per name; one template per distinct exercise list (newest wins); skip lists
        //    an existing template already covers.
        let existingTemplates = try context.fetch(FetchDescriptor<WorkoutTemplate>())
        var templateIDByKey: [String: UUID] = [:]
        for t in existingTemplates {
            let key = t.sortedExercises.compactMap { $0.exercise?.name }.joined(separator: "\n")
            if templateIDByKey[key] == nil { templateIDByKey[key] = t.id }
        }
        var newestByName: [String: Group] = [:]
        for g in groups where !g.exerciseNames.isEmpty {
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
            for (order, exerciseName) in g.exerciseNames.enumerated() {
                let te = TemplateExercise(order: order, exercise: exercise(exerciseName))
                template.exercises.append(te)
                for s in parseSets(g.rows.filter { value($0, "Exercise Name") == exerciseName }, value: value, number: number) {
                    te.sets.append(TemplateSet(order: te.sets.count, type: s.type, weight: s.weight, reps: s.reps,
                                               seconds: s.seconds, restSeconds: s.rest))
                }
            }
            templateIDByKey[g.key] = template.id
            summary.templates += 1
        }

        // 4. Workouts, skipping ones already stored.
        var existing = Set(try context.fetch(FetchDescriptor<Workout>()).map { "\($0.startedAt.timeIntervalSince1970)|\($0.name)" })
        for (i, g) in groups.enumerated() {
            let id = "\(g.date.timeIntervalSince1970)|\(g.name)"
            if existing.contains(id) { summary.skipped += 1; continue }
            existing.insert(id)
            let first = g.rows[0]
            let duration = Fmt.parseStrongDuration(value(first, "Duration"))
            let notes = g.rows.lazy.map { value($0, "Workout Notes") }.first { !$0.isEmpty } ?? ""
            let workout = Workout(name: g.name, startedAt: g.date, endedAt: g.date.addingTimeInterval(duration),
                                  notes: unescape(notes), templateID: templateIDByKey[g.key])
            context.insert(workout)
            for (order, exerciseName) in g.exerciseNames.enumerated() {
                let exRows = g.rows.filter { value($0, "Exercise Name") == exerciseName }
                let exNotes = exRows.lazy.map { value($0, "Notes") }.first { !$0.isEmpty } ?? ""
                let entry = WorkoutExercise(order: order, exercise: exercise(exerciseName), notes: unescape(exNotes))
                workout.entries.append(entry)
                for s in parseSets(exRows, value: value, number: number) {
                    entry.sets.append(SetEntry(order: entry.sets.count, type: s.type, weight: s.weight, reps: s.reps,
                                               distance: s.distance, seconds: s.seconds, rpe: s.rpe,
                                               completedAt: g.date, restSeconds: s.rest))
                    summary.sets += 1
                }
            }
            summary.workouts += 1
            if summary.workouts % 100 == 0 {
                try context.save()
                progress(0.9 * Double(i + 1) / Double(groups.count))
            }
        }
        try context.save()
        progress(0.9)

        // 5. PR flags in one chronological pass.
        try Stats.recomputePRs(in: context)
        progress(1)
        return summary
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

    /// Set rows in order; a "Rest Timer" row sets the rest of the set just before it.
    private static func parseSets(_ rows: [Row], value: (Row, String) -> String, number: (Row, String) -> Double?) -> [ParsedSet] {
        var sets: [ParsedSet] = []
        for row in rows {
            let order = value(row, "Set Order")
            if order == StrongColumns.restTimer {
                if !sets.isEmpty { sets[sets.count - 1].rest = Int(number(row, "Seconds") ?? 0) }
                continue
            }
            let positive: (Double?) -> Double? = { $0.flatMap { $0 > 0 ? $0 : nil } }
            sets.append(ParsedSet(
                type: SetType(letter: order) ?? .normal,
                weight: number(row, "Weight"),
                reps: number(row, "Reps").map { Int($0) },
                distance: positive(number(row, "Distance")),
                seconds: positive(number(row, "Seconds")),
                rpe: number(row, "RPE")))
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
