import Foundation
import SwiftData

/// Writes finished workouts in Strong's classic CSV layout, in local time of `timeZone` like Strong does.
///
/// Export, import into an empty store and export again gives the same bytes. So everything the importer would change is
/// written the way it comes back: names and notes trimmed, implausible values (`ValueLimits`) left out, workouts in the
/// order of their written start. A workout without sets has no rows in this format and is left out.
public enum StrongCSVExporter {
    /// `weightUnit`: the Weight column's unit. Strong writes the app's unit with no unit column, and the importer reads
    /// it back the same way.
    public static func export(context: ModelContext, timeZone: TimeZone = .current, weightUnit: WeightUnit = .lb) throws -> String {
        export(try finished(context), timeZone: timeZone, weightUnit: weightUnit)
    }

    public static func export(_ workouts: [Workout], timeZone: TimeZone = .current, weightUnit: WeightUnit = .lb) -> String {
        header + inFileOrder(workouts, timeZone).map { rows($0.workout, date: $0.date, weightUnit) }.joined()
    }

    public struct FileResult: Equatable, Sendable {
        public let url: URL
        public let workouts: Int
    }

    /// Writes every finished workout to `url`, workout by workout, off the main thread. The file appears there only when
    /// it is complete. `progress` (0...1) is called off the main thread.
    public static func write(_ container: ModelContainer, to url: URL, timeZone: TimeZone = .current,
                             weightUnit: WeightUnit = .lb,
                             progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> FileResult {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let context = ModelContext(container)
            let workouts = inFileOrder(try finished(context), timeZone)
            let partial = url.deletingLastPathComponent().appending(path: "\(UUID().uuidString).partial")
            defer { try? fm.removeItem(at: partial) }
            try Data(header.utf8).write(to: partial)
            let file = try FileHandle(forWritingTo: partial)
            defer { try? file.close() }
            try file.seekToEnd()
            var written = 0
            for (i, item) in workouts.enumerated() {
                let text = rows(item.workout, date: item.date, weightUnit)
                if !text.isEmpty { written += 1 }
                try file.write(contentsOf: Data(text.utf8))
                if i % 25 == 0 { progress(Double(i) / Double(workouts.count)) }
            }
            try file.close()
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            try fm.moveItem(at: partial, to: url)
            progress(1)
            return FileResult(url: url, workouts: written)
        }.value
    }

    private static func finished(_ context: ModelContext) throws -> [Workout] {
        try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)]))
    }

    /// By written time, then name: the hour that clocks repeat in autumn would otherwise come back in another order.
    private static func inFileOrder(_ workouts: [Workout], _ timeZone: TimeZone) -> [(date: String, workout: Workout)] {
        let df = StrongColumns.dateFormatter(timeZone)
        return workouts.map { (df.string(from: $0.startedAt), $0) }.sorted { a, b in
            if a.0 != b.0 { return a.0 < b.0 }
            return (name(a.1), a.1.startedAt, a.1.id.uuidString) < (name(b.1), b.1.startedAt, b.1.id.uuidString)
        }
    }

    // MARK: Rows

    private static let header = StrongColumns.all.joined(separator: ",") + "\n"

    /// One exercise of a workout as the importer reads it back.
    struct Block {
        let name: String
        var notes: String
        var sets: [Values]
        var hasNumberedSet: Bool { sets.contains { $0.type == .normal } }
    }

    /// A set without what the importer refuses.
    struct Values {
        let type: SetType, weight: Double?, reps: Int?, distance: Double?, seconds: Double?, rpe: Double?, rest: Int

        init(_ set: SetEntry) {
            func positive(_ value: Double?, _ range: ClosedRange<Double>) -> Double? { ValueLimits.valid(value, range).flatMap { $0 > 0 ? $0 : nil } }
            type = set.type
            weight = ValueLimits.valid(set.weight, ValueLimits.weight)
            reps = set.reps.flatMap { ValueLimits.valid(Double($0), ValueLimits.reps) == nil ? nil : $0 }
            distance = positive(set.distance, ValueLimits.distance)
            seconds = positive(set.seconds, ValueLimits.seconds)
            rpe = ValueLimits.valid(set.rpe, ValueLimits.rpe)
            rest = ValueLimits.valid(Double(set.restSeconds), ValueLimits.rest).map { Int($0) } ?? 0
        }
    }

    /// The exercises with sets. The file shows that the same exercise starts again only by a set number going back to
    /// 1, so when it comes twice in a row, warm-ups that open the second one count to the first (notes are kept).
    static func blocks(of workout: Workout) -> [Block] {
        var blocks: [Block] = []
        for entry in workout.sortedEntries where !entry.sets.isEmpty {
            let exercise = oneLine(entry.exercise?.name ?? "")
            var block = Block(name: exercise.isEmpty ? "Unknown" : exercise, notes: noteText(entry.notes), sets: entry.sortedSets.map(Values.init))
            if var last = blocks.last, last.name == block.name {
                let moving = last.hasNumberedSet ? block.sets.prefix { $0.type != .normal } : block.sets[...]
                last.sets += moving
                block.sets.removeFirst(moving.count)
                if block.sets.isEmpty {
                    last.notes = [last.notes, block.notes].filter { !$0.isEmpty }.joined(separator: "\\n")
                }
                blocks[blocks.count - 1] = last
            }
            if !block.sets.isEmpty { blocks.append(block) }
        }
        return blocks
    }

    /// All lines of one workout, each ending in a newline; empty without sets.
    private static func rows(_ workout: Workout, date: String, _ unit: WeightUnit) -> String {
        // kg to 3 decimals: 100 lb -> 45.359, which reads back as 99.9994 lb and writes 45.359 again.
        func fileWeight(_ lb: Double) -> Double { unit == .lb ? lb : (lb * WeightUnit.kgPerLb * 1000).rounded() / 1000 }
        let duration = Fmt.duration(ValueLimits.valid(workout.duration(), ValueLimits.duration) ?? 0)
        let start = "\(date),\(quoted(name(workout))),\(duration),"
        var workoutNotes = quoted(noteText(workout.notes))
        var text = ""
        for block in blocks(of: workout) {
            let row = start + quoted(block.name) + ","
            // Strong fills the notes columns ("" when there are none) in the first row only.
            var notes = quoted(block.notes)
            var number = 0
            for set in block.sets {
                if set.type == .normal { number += 1 }
                let order = set.type.letter ?? String(number)
                text += row + "\(order),\(decimal(set.weight.map(fileWeight))),\(decimal(set.reps.map(Double.init))),"
                    + "\(set.distance.map { String($0) } ?? "0"),\(decimal(set.seconds ?? 0)),\(notes),\(workoutNotes),\(decimal(set.rpe))\n"
                notes = ""
                workoutNotes = ""
                if set.rest > 0 { text += row + "\(StrongColumns.restTimer),0,0.0,0,\(decimal(Double(set.rest))),,,\n" }
            }
        }
        return text
    }

    private static func decimal(_ value: Double?) -> String { value.map { String($0) } ?? "" }
    private static func quoted(_ text: String) -> String { CSV.escape(text, force: true) }

    private static func name(_ workout: Workout) -> String {
        let name = oneLine(workout.name)
        return name.isEmpty ? "Workout" : name
    }

    private static func oneLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Newlines as a literal backslash-n, like Strong.
    private static func noteText(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).joined(separator: "\\n")
            .trimmingCharacters(in: .whitespaces)
    }
}
