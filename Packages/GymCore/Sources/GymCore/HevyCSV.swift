import Foundation
import SwiftData

/// Imports Hevy's workout CSV export (Profile > Settings > Export & import data > Export workouts).
///
/// Assumed layout (English app, columns read by header name; checked against public Hevy exports, Dec 2026):
/// `title, start_time, end_time, description, exercise_title, superset_id, exercise_notes, set_index, set_type,
/// weight_lbs | weight_kg, reps, distance_miles | distance_km, duration_seconds, rpe`, one row per set, times as
/// local wall clock "21 May 2025, 20:44", set_type "normal" / "warmup" / "failure" / "dropset".
///
/// The rows are rewritten as Strong's layout (weights in lb, distance in miles) and go through `StrongCSVImporter`,
/// so matching, idempotency (the same file twice adds nothing) and PR flags are exactly the Strong import's.
public enum HevyCSV {
    public enum Failure: LocalizedError, Equatable {
        case missingColumns([String])
        case badRow(line: Int, reason: String)

        public var errorDescription: String? {
            switch self {
            case .missingColumns(let names):
                "This doesn't look like a Hevy export: missing column(s) \(names.joined(separator: ", ")). Export with Hevy set to English."
            case .badRow(let line, let reason): "Can't read line \(line) of the CSV: \(reason)"
            }
        }
    }

    static let required = ["title", "start_time", "end_time", "exercise_title", "set_index", "set_type", "reps"]
    static let lbPerKg = 1 / 0.45359237
    static let milesPerKm = 1 / 1.609344

    /// Whether the file's header is Hevy's (Strong's starts with "Date,Workout Name").
    public static func isHevy(_ text: String) -> Bool {
        guard let header = CSV.parse(String(firstLine(text))).first else { return false }
        let names = Set(header.map { $0.trimmingCharacters(in: .whitespaces) })
        return names.contains("exercise_title") && names.contains("start_time")
    }

    public static func importCSV(_ text: String, into container: ModelContainer, timeZone: TimeZone = .current,
                                 progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary {
        try await StrongCSVImporter.importCSV(try strongCSV(from: text), into: container, timeZone: timeZone, progress: progress)
    }

    /// Synchronous import (tests).
    public static func run(_ text: String, context: ModelContext, timeZone: TimeZone = .current) throws -> ImportSummary {
        try StrongCSVImporter.run(try strongCSV(from: text), context: context, timeZone: timeZone)
    }

    /// The same workouts in Strong's CSV layout.
    static func strongCSV(from text: String) throws -> String {
        let rows = CSV.parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        let header = rows.first?.map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        let missing = required.filter { !header.contains($0) }
        guard missing.isEmpty else { throw Failure.missingColumns(missing) }
        let index = Dictionary(header.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let kg = index["weight_kg"] != nil && index["weight_lbs"] == nil
        let km = index["distance_km"] != nil && index["distance_miles"] == nil

        var out = StrongColumns.all.joined(separator: ",") + "\n"
        var lastBlock: (key: String, setIndex: Int)?
        var setNumber = 0
        for (offset, fields) in rows.dropFirst().enumerated() {
            if fields.allSatisfy({ $0.isEmpty }) { continue }
            func value(_ column: String) -> String {
                guard let i = index[column], i < fields.count else { return "" }
                return fields[i].trimmingCharacters(in: .whitespaces)
            }
            func number(_ column: String) -> Double? { Double(value(column)) }
            let line = offset + 2
            guard let start = wallClock(value("start_time")) else {
                throw Failure.badRow(line: line, reason: "start time \"\(value("start_time"))\" is not a date")
            }
            let end = wallClock(value("end_time")) ?? start
            let duration = max(0, Int(end.timeIntervalSince(start)))
            let date = strongDate.string(from: start)

            // A new exercise block when the exercise changes or its set numbers start over.
            let exercise = value("exercise_title")
            let key = "\(date)|\(value("title"))|\(exercise)"
            let setIndex = Int(value("set_index")) ?? 0
            if lastBlock?.key != key || setIndex <= lastBlock!.setIndex { setNumber = 0 }
            lastBlock = (key, setIndex)

            let order: String
            switch value("set_type").lowercased() {
            case "warmup": order = "W"
            case "failure": order = "F"
            case "dropset": order = "D"
            default: setNumber += 1; order = String(setNumber)
            }
            let weight = kg ? number("weight_kg").map { $0 * lbPerKg } : number("weight_lbs")
            let distance = km ? number("distance_km").map { $0 * milesPerKm } : number("distance_miles")
            let fieldsOut = [
                date, CSV.escape(value("title"), force: true), "\(duration)s", CSV.escape(exercise, force: true), order,
                weight.map { String($0) } ?? "", value("reps"), distance.map { String($0) } ?? "0", value("duration_seconds"),
                CSV.escape(value("exercise_notes"), force: true), CSV.escape(value("description"), force: true), value("rpe"),
            ]
            out += fieldsOut.joined(separator: ",") + "\n"
        }
        return out
    }

    private static func firstLine(_ text: String) -> Substring {
        let t = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : Substring(text)
        return t.prefix { $0 != "\n" && $0 != "\r\n" && $0 != "\r" }
    }

    /// Hevy's local time read as if it were UTC, so it is written back unchanged as Strong's local time.
    private static func wallClock(_ text: String) -> Date? {
        for f in hevyDates { if let d = f.date(from: text) { return d } }
        return nil
    }

    private static func utcFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    private static let hevyDates = ["d MMM yyyy, HH:mm", "d MMM yyyy, HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"].map(utcFormatter)
    private static let strongDate = utcFormatter("yyyy-MM-dd HH:mm:ss")
}
