import Foundation
import SwiftData
import Testing
@testable import GymCore

let realCSVURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "data/strong_workouts.csv")

let newYork = TimeZone(identifier: "America/New_York")!

func makeContext() throws -> ModelContext {
    let context = ModelContext(try GymStore.makeContainer(inMemory: true))
    context.autosaveEnabled = false
    return context
}

func count<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) throws -> Int {
    try context.fetchCount(FetchDescriptor<T>())
}

let header = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE\n"

@Suite struct CSVParsingTests {
    @Test func quotedFieldsCommasNewlinesAndEscapedQuotes() {
        let rows = CSV.parse("a,\"b,c\",\"say \"\"hi\"\"\"\r\n\"multi\nline\",,x\n")
        #expect(rows == [["a", "b,c", "say \"hi\""], ["multi\nline", "", "x"]])
    }

    @Test func noTrailingNewlineAndEmptyQuoted() {
        #expect(CSV.parse("1,\"\"") == [["1", ""]])
        #expect(CSV.parse("") == [])
    }

    @Test func escapeRoundTrips() {
        let fields = ["plain", "a,b", "q\"uote", "line\nbreak", ""]
        let line = fields.map { CSV.escape($0) }.joined(separator: ",")
        #expect(CSV.parse(line) == [fields])
    }

    @Test func durationParsing() {
        #expect(Fmt.parseStrongDuration("8m") == 480)
        #expect(Fmt.parseStrongDuration("1h 5m") == 3900)
        #expect(Fmt.parseStrongDuration("45s") == 45)
        #expect(Fmt.parseStrongDuration("1h") == 3600)
        #expect(Fmt.parseStrongDuration("") == 0)
    }
}

@Suite(.serialized) struct ImporterTests {
    @Test func realFileImportsExactlyAndIsIdempotent() throws {
        let text = try String(contentsOf: realCSVURL, encoding: .utf8)
        let context = try makeContext()
        let summary = try StrongCSVImporter.run(text, context: context, timeZone: newYork)
        #expect(summary.workouts == 1358)
        #expect(try context.fetch(FetchDescriptor<Workout>()).allSatisfy { $0.timeZoneID == "America/New_York" })
        #expect(summary.sets == 5841)
        #expect(summary.exercises == 21)
        #expect(summary.templates == 21)
        #expect(summary.skipped == 0)
        #expect(try count(Workout.self, context) == 1358)
        #expect(try count(SetEntry.self, context) == 5841)
        #expect(try count(Exercise.self, context) == 21)
        #expect(try count(WorkoutTemplate.self, context) == 21)

        // Names are trimmed; rests attach to the set before the "Rest Timer" row.
        let df = StrongColumns.dateFormatter(newYork)
        let last = try #require(try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])).first)
        #expect(last.name == "Cable Lateral Raise")
        #expect(last.startedAt == df.date(from: "2026-12-11 19:33:20"))
        #expect(last.duration() == 660)
        let lastSets = last.sortedEntries[0].sortedSets
        #expect(lastSets.map(\.restSeconds).allSatisfy { $0 == 70 })
        #expect(lastSets.last?.weight == 10 && lastSets.last?.reps == 7)

        let legExt = df.date(from: "2025-05-12 17:20:21")!
        let w = try #require(try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.startedAt == legExt })).first)
        #expect(w.sortedEntries[0].sortedSets.map(\.restSeconds).allSatisfy { $0 == 90 })
        let first = df.date(from: "2024-03-25 18:21:35")!
        let w1 = try #require(try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.startedAt == first })).first)
        #expect(w1.sortedEntries[0].sortedSets.map(\.restSeconds) == [0, 0, 0, 0])
        #expect(w1.sortedEntries[0].sortedSets.map(\.reps) == [15, 15, 10, 7])

        // Library body parts for all 21 imported exercises.
        for e in try context.fetch(FetchDescriptor<Exercise>()) {
            #expect(ExerciseLibrary.item(named: e.name) != nil, "\(e.name) missing from library")
            #expect(e.bodyPart != .other)
        }
        #expect(ExerciseLibrary.bodyPart(for: "Face Pull (Cable)") == .shoulders)
        #expect(ExerciseLibrary.category(for: "Pull Up (Assisted)") == .assistedBodyweight)

        // Templates: Wrist Roller has 4 names, newest wins; workouts link to templates.
        let wrist = try context.fetch(FetchDescriptor<WorkoutTemplate>()).filter { $0.sortedExercises.first?.exercise?.name == "Wrist Roller" }
        #expect(wrist.map(\.name) == ["Reverse Wrist Curls (forearms) Height: 2"])
        #expect(try context.fetch(FetchDescriptor<Workout>()).allSatisfy { $0.templateID != nil })

        // PR pass ran: the very first set of an exercise is a PR.
        #expect(w1.sortedEntries[0].sortedSets[0].isPR)

        // Second import adds nothing.
        let again = try StrongCSVImporter.run(text, context: context, timeZone: newYork)
        #expect(again.workouts == 0 && again.sets == 0 && again.exercises == 0 && again.templates == 0)
        #expect(again.skipped == 1358)
        #expect(try count(Workout.self, context) == 1358)
        #expect(try count(SetEntry.self, context) == 5841)
        #expect(try count(WorkoutTemplate.self, context) == 21)

        // Library seeding is idempotent and keeps imported exercises.
        let added = try ExerciseLibrary.seed(into: context)
        #expect(added == ExerciseLibrary.items.count - 21)
        #expect(try ExerciseLibrary.seed(into: context) == 0)

        // Export -> import round trip into a fresh store.
        let exported = try StrongCSVExporter.export(context: context, timeZone: newYork)
        let fresh = try makeContext()
        let rt = try StrongCSVImporter.run(exported, context: fresh, timeZone: newYork)
        #expect(rt.workouts == 1358 && rt.sets == 5841 && rt.exercises == 21 && rt.templates == 21)
        func fingerprint(_ ctx: ModelContext) throws -> [String] {
            try ctx.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).map { w in
                let sets = w.sortedEntries.flatMap { e in e.sortedSets.map { "\(e.exercise!.name):\($0.typeRaw):\($0.weight ?? -1)x\($0.reps ?? -1)r\($0.restSeconds)" } }
                return "\(w.startedAt.timeIntervalSince1970)|\(w.name)|\(w.duration())|\(w.notes)|\(sets)"
            }
        }
        #expect(try fingerprint(context) == fingerprint(fresh))
        #expect(StrongCSVExporter.export(try fresh.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])), timeZone: newYork) == exported)
    }

    @Test func smallFileWithNotesSetTypesAndQuotedCommas() throws {
        let csv = header + #"""
        2026-01-05 18:00:00,"Bench, heavy ",1h 5m,"Bench Press (Barbell)",W,45.0,10.0,0,0.0,"","Odd left\nEven right",
        2026-01-05 18:00:00,"Bench, heavy ",1h 5m,"Bench Press (Barbell)",Rest Timer,0,0.0,0,60.0,,,
        2026-01-05 18:00:00,"Bench, heavy ",1h 5m,"Bench Press (Barbell)",1,135.0,5.0,0,0.0,"felt ""good""",,8.5
        2026-01-05 18:00:00,"Bench, heavy ",1h 5m,"Bench Press (Barbell)",F,135.0,3.0,0,0.0,,,
        2026-01-05 18:00:00,"Bench, heavy ",1h 5m,"Bench Press (Barbell)",Rest Timer,0,0.0,0,135.0,,,

        """#
        let context = try makeContext()
        let s = try StrongCSVImporter.run(csv, context: context, timeZone: newYork)
        #expect(s.workouts == 1 && s.sets == 3 && s.exercises == 1 && s.templates == 1)
        let w = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(w.name == "Bench, heavy")
        #expect(w.notes == "Odd left\nEven right")
        #expect(w.duration() == 3900)
        let entry = w.sortedEntries[0]
        #expect(entry.notes == "felt \"good\"")
        #expect(entry.sortedSets.map(\.type) == [.warmup, .normal, .failure])
        #expect(entry.sortedSets.map(\.restSeconds) == [60, 0, 135])
        #expect(entry.sortedSets[1].rpe == 8.5)
        #expect(entry.exercise?.category == .barbell)
        #expect(Stats.volume(w) == 135 * 5 + 135 * 3)

        let exported = StrongCSVExporter.export([w], timeZone: newYork)
        let fresh = try makeContext()
        _ = try StrongCSVImporter.run(exported, context: fresh, timeZone: newYork)
        let w2 = try #require(try fresh.fetch(FetchDescriptor<Workout>()).first)
        #expect(w2.notes == w.notes && w2.sortedEntries[0].notes == entry.notes)
        #expect(w2.sortedEntries[0].sortedSets.map(\.type) == [.warmup, .normal, .failure])
        #expect(w2.sortedEntries[0].sortedSets.map(\.restSeconds) == [60, 0, 135])
    }

    /// Strong writes the app's unit with no unit column: a kg user's file holds kg, stored as lb.
    @Test func kilogramFilesAreStoredInPounds() throws {
        let context = try makeContext()
        _ = try StrongCSVImporter.run(header + "2026-01-01 10:00:00,A,8m,Bench Press,1,100,5,0,0,,,\n", context: context,
                                      timeZone: newYork, weightUnit: .kg)
        let w = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(abs((w.sortedEntries[0].sortedSets[0].weight ?? 0) - 220.462) < 0.001)
    }

    /// Phones with a decimal comma export with semicolons ("92,5").
    @Test func semicolonFilesWithDecimalCommas() throws {
        let context = try makeContext()
        let text = header.replacingOccurrences(of: ",", with: ";") + "2026-01-01 10:00:00;A;8m;Bench Press;1;92,5;5;0;0;;;\n"
        _ = try StrongCSVImporter.run(text, context: context, timeZone: newYork, weightUnit: .kg)
        let set = try #require(try context.fetch(FetchDescriptor<Workout>()).first?.sortedEntries[0].sortedSets[0])
        #expect(abs((set.weight ?? 0) - 92.5 / WeightUnit.kgPerLb) < 0.001 && set.reps == 5)
    }

    /// Export in kg, import in kg into an empty store: the same weights (to 0.01 lb), and the file is stable.
    @Test func kilogramExportRoundTrips() throws {
        let context = try makeContext()
        _ = try StrongCSVImporter.run(header + "2026-01-01 10:00:00,A,8m,Bench Press,1,100,5,0,0,,,\n", context: context, timeZone: newYork)
        let file = try StrongCSVExporter.export(context: context, timeZone: newYork, weightUnit: .kg)
        #expect(file.contains(",45.359,"))
        let other = try makeContext()
        _ = try StrongCSVImporter.run(file, context: other, timeZone: newYork, weightUnit: .kg)
        let back = try #require(try other.fetch(FetchDescriptor<Workout>()).first?.sortedEntries[0].sortedSets[0].weight)
        #expect(abs(back - 100) < 0.01)
        #expect(try StrongCSVExporter.export(context: other, timeZone: newYork, weightUnit: .kg) == file)
    }

    @Test func rejectsOtherLayouts() throws {
        let context = try makeContext()
        let semicolon = "Date;Workout Name;Exercise Name;Set Order;Weight (kg);Reps\n2026-01-01 10:00:00;A;B;1;50;5\n"
        #expect(throws: StrongCSVError.self) { try StrongCSVImporter.run(semicolon, context: context) }
        let units = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Weight Unit,Reps,Distance,Distance Unit,Seconds,Notes,Workout Notes,RPE\n"
        #expect(throws: StrongCSVError.self) { try StrongCSVImporter.run(units, context: context) }
        #expect(throws: StrongCSVError.self) { try StrongCSVImporter.run("Foo,Bar\n1,2\n", context: context) }
        let badDate = header + "05/01/2026,A,8m,B,1,10,5,0,0,,,\n"
        #expect(throws: StrongCSVError.badRow(line: 2, reason: "date \"05/01/2026\" is not yyyy-MM-dd HH:mm:ss")) {
            try StrongCSVImporter.run(badDate, context: context)
        }
        #expect(try count(Workout.self, context) == 0)
        #expect(StrongCSVError.unsupportedLayout("x").errorDescription?.contains("Unsupported Strong export layout") == true)
    }

    @Test func columnsAreReadByHeaderName() throws {
        let csv = "Workout Name,Date,Exercise Name,Duration,Set Order,Reps,Weight,Distance,Seconds,Notes,Workout Notes\n"
            + "\"Rows\",2026-02-01 09:00:00,\"Seated Row (Cable)\",10m,1,12.0,70.0,0,0.0,,\n"
        let context = try makeContext()
        _ = try StrongCSVImporter.run(csv, context: context, timeZone: newYork)
        let set = try #require(try context.fetch(FetchDescriptor<SetEntry>()).first)
        #expect(set.weight == 70 && set.reps == 12)
    }
}
