import Foundation
import SwiftData
import Testing
@testable import GymCore

let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

/// The bundled file, and the one builds before 2026-12 shipped (1,349 workouts, up to Dec 9).
let bundledCSV = try! String(contentsOf: realCSVURL, encoding: .utf8)
let firstBundledCSV = bundledCSV.split(separator: "\n").filter { $0.hasPrefix("Date") || $0.prefix(19) <= BundledImport.firstFileNewest }.joined(separator: "\n")

/// An updated app with a longer bundled file, on a store that has the earlier one.
@Suite(.serialized) struct BundledUpdateTests {
    /// The phone as an earlier build left it: imported in `zone`, no note of which file.
    private func phone(_ zone: TimeZone, csv: String = firstBundledCSV) throws -> (container: ModelContainer, defaults: UserDefaults) {
        let container = try GymStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        #expect(try StrongCSVImporter.run(csv, context: context, timeZone: zone).workouts > 0)
        return (container, try done())
    }

    private func done() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "bundle-\(UUID())"))
        BundledImport.markDone(defaults)
        return defaults
    }

    private func workouts(_ container: ModelContainer) throws -> [Workout] {
        try ModelContext(container).fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
    }

    private func flags(_ workouts: [Workout]) -> [[Bool]] {
        workouts.map { $0.sortedEntries.flatMap(\.sortedSets).flatMap { [$0.isWeightPR, $0.isOneRMPR, $0.isVolumePR, $0.isRepPR] } }
    }

    /// When each template was last done, by its first exercise.
    private func templates(_ c: ModelContainer) throws -> [String: Date?] {
        Dictionary(try ModelContext(c).fetch(FetchDescriptor<WorkoutTemplate>()).map { ($0.sortedExercises.first?.exercise?.name ?? "", $0.lastPerformedAt) }, uniquingKeysWith: { a, _ in a })
    }

    @Test(arguments: [newYork, losAngeles, TimeZone(identifier: "Asia/Kolkata")!])
    func addsExactlyTheNineNewOnesWhateverTheZoneOfTheFirstImport(_ zone: TimeZone) async throws {
        let (container, defaults) = try phone(zone)
        let before = try workouts(container).map(\.startedAt)
        #expect(before.count == 1349)
        #expect(try BundledImport.newWorkouts(bundledCSV, container: container, defaults: defaults) == 9)
        #expect(try workouts(container).count == 1349) // only counted
        let summary = try #require(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults))
        #expect(summary.workouts == 9 && summary.sets == 39 && summary.exercises == 0 && summary.templates == 0)
        let after = try workouts(container)
        #expect(after.count == 1358)
        #expect(Set(after.map(\.startedAt)).isSuperset(of: before)) // nothing stored was moved
        let df = StrongColumns.dateFormatter(newYork)
        #expect(after.suffix(9).first?.startedAt == df.date(from: "2026-12-10 18:53:10")) // the real moment
        #expect(after.last?.startedAt == df.date(from: "2026-12-11 19:33:20"))

        // Again: nothing, also when the note of it is lost.
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try BundledImport.newWorkouts(bundledCSV, container: container, defaults: try done()) == 0)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: try done())?.workouts == 0)
        #expect(try workouts(container).count == 1358)
    }

    @Test func prFlagsAndTemplateDatesAreAsAfterACleanImport() async throws {
        let (container, defaults) = try phone(newYork)
        _ = try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)
        let clean = try GymStore.makeContainer(inMemory: true)
        _ = try StrongCSVImporter.run(bundledCSV, context: ModelContext(clean), timeZone: newYork)
        #expect(try flags(workouts(container)) == flags(workouts(clean)))
        #expect(try templates(container) == templates(clean))
    }

    /// The same through "Import Strong CSV" in Settings, where rows are read in the phone's zone.
    @Test(arguments: [(newYork, losAngeles), (losAngeles, newYork)])
    func manualImportInAnotherZone(_ first: TimeZone, _ second: TimeZone) throws {
        let (container, _) = try phone(first)
        let context = ModelContext(container)
        // An edited workout and a renamed exercise still count as the same.
        let stored = try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
        stored[700].name = "Renamed"
        stored[700].sortedEntries[0].sortedSets[0].weight = 999
        try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Lat Pulldown (Cable)" }).name = "Pulldown"
        try context.save()
        let summary = try StrongCSVImporter.run(bundledCSV, context: context, timeZone: second)
        #expect(summary.workouts == 9 && summary.skipped == 1349 && summary.exercises == 0)
        let again = try StrongCSVImporter.run(bundledCSV, context: context, timeZone: first)
        #expect(again.workouts == 0 && again.skipped == 1358)
        #expect(try count(Workout.self, context) == 1358)
    }

    @Test func deletedDataStaysDeleted() async throws {
        // Everything deleted.
        let (container, defaults) = try phone(newYork)
        let context = ModelContext(container)
        try DataReset.deleteAll(context: context, photosDirectory: URL.temporaryDirectory.appending(path: "none-\(UUID())"))
        #expect(try BundledImport.newWorkouts(bundledCSV, container: container, defaults: defaults) == 0)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try count(Workout.self, context) == 0)

        // Everything deleted, then he logged something himself.
        let own = Workout(name: "Mine", startedAt: Date(timeIntervalSince1970: 1_797_000_000), endedAt: Date(timeIntervalSince1970: 1_797_000_600))
        context.insert(own)
        try context.save()
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try count(Workout.self, context) == 1)

        // Noted for this file: the next launches do not go through it again.
        #expect(defaults.string(forKey: BundledImport.foreignKey) == BundledImport.fingerprint(bundledCSV))

        // A backup with the earlier history is restored later: now the new ones belong.
        BundledImport.checkFileAgain(defaults)
        _ = try StrongCSVImporter.run(firstBundledCSV, context: context, timeZone: newYork)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts == 9)
    }

    @Test func singleDeletedWorkoutsDoNotComeBack() async throws {
        let (container, defaults) = try phone(losAngeles)
        let context = ModelContext(container)
        for w in try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).prefix(3) { context.delete(w) }
        try context.save()
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts == 9)
        #expect(try count(Workout.self, context) == 1355)
    }

    @Test func neverRunsBeforeTheFirstImportAndNotAfterAFreshOne() async throws {
        let container = try GymStore.makeContainer(inMemory: true)
        let defaults = try #require(UserDefaults(suiteName: "bundle-\(UUID())"))
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try workouts(container).isEmpty)
        #expect(try BundledImport.runIfNeeded(bundledCSV, context: ModelContext(container), defaults: defaults)?.workouts == 1358)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        // The next, longer file: only its new row, though the store never saw the note of builds before.
        let next = bundledCSV + "2026-12-20 10:00:00,\"Legs\",10m,\"Leg Curls\",1,50.0,10.0,0,0.0,\"\",\"\",\n"
        #expect(try await BundledImport.addNew(next, container: container, defaults: defaults)?.workouts == 1)
        #expect(try workouts(container).count == 1359)
    }

    /// Killed before the save or right after it: at no point is there half an update, whatever the size.
    @Test func updateIsOneSave() async throws {
        let (container, defaults) = try phone(newYork, csv: String(firstBundledCSV.split(separator: "\n").prefix(200).joined(separator: "\n")))
        defaults.set("2024-04-01 00:00:00", forKey: BundledImport.newestKey)
        final class Seen: @unchecked Sendable { var counts: [Int] = [] }
        let seen = Seen(), before = try workouts(container).count
        let token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
            guard let context = note.object as? ModelContext, context.container === container else { return }
            seen.counts.append((try? ModelContext(container).fetchCount(FetchDescriptor<Workout>())) ?? -1)
        }
        defer { NotificationCenter.default.removeObserver(token) }
        let added = try #require(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)).workouts
        #expect(added > 1000)
        #expect(seen.counts == [before + added])
    }

    @Test func badRowChangesNothing() async throws {
        let (container, defaults) = try phone(newYork)
        await #expect(throws: StrongCSVError.self) {
            try await BundledImport.addNew(bundledCSV + "someday,A,8m,B,1,10,5,0,0,,,\n", container: container, defaults: defaults)
        }
        #expect(try workouts(container).count == 1349)
    }

    @Test func twoImportsAtOnceAddOnce() async throws {
        let (container, defaults) = try phone(newYork)
        async let manual = StrongCSVImporter.importCSV(bundledCSV, into: container, timeZone: losAngeles)
        async let update = BundledImport.addNew(bundledCSV, container: container, defaults: defaults)
        let added = try await manual.workouts + (update?.workouts ?? 0)
        #expect(added == 9)
        #expect(try workouts(container).count == 1358)
    }

    // MARK: Logged in GymLog at the same time

    /// Only the very same sets count as the same workout. Anything else is added: he can delete a double, but would
    /// never notice a missing one.
    @Test func onlyTheSameSetsLoggedInGymLogAreLeftOut() async throws {
        let (container, defaults) = try phone(newYork)
        let context = ModelContext(container)
        let df = StrongColumns.dateFormatter(newYork)
        let strong = try makeContext()
        _ = try StrongCSVImporter.run(bundledCSV, context: strong, timeZone: newYork)
        func log(_ start: String, _ exercise: String, minutes: Double, sets: [(Double, Int)]) throws {
            let e = try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.name == exercise })
            let from = try #require(df.date(from: start))
            let w = Workout(name: "In GymLog", startedAt: from, endedAt: from.addingTimeInterval(minutes * 60))
            context.insert(w)
            let entry = WorkoutExercise(order: 0, exercise: e)
            w.entries.append(entry)
            for (i, s) in sets.enumerated() {
                entry.sets.append(SetEntry(order: i, weight: s.0, reps: s.1, completedAt: from.addingTimeInterval(40 * Double(i + 1))))
            }
        }
        func setsInStrong(_ start: String) throws -> [(Double, Int)] {
            let date = try #require(df.date(from: start))
            let w = try #require(try strong.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.startedAt == date })).first)
            return w.sortedEntries[0].sortedSets.map { ($0.weight ?? 0, $0.reps ?? 0) }
        }
        // "Cable Row", logged in both apps: the only one left out.
        try log("2026-12-10 18:55:00", "Seated Row (Cable)", minutes: 10, sets: setsInStrong("2026-12-10 18:53:10"))
        // The verifier's case: one light set during "Lateral Pulldown".
        try log("2026-12-10 19:41:00", "Lat Pulldown (Cable)", minutes: 1, sets: [(5, 10)])
        // All but the last set of "Cable Face Pull".
        try log("2026-12-10 19:21:00", "Face Pull (Cable)", minutes: 5, sets: setsInStrong("2026-12-10 19:20:25").dropLast())
        // The same sets as "Preacher Curls", hours later.
        try log("2026-12-11 23:00:00", "Preacher Curl (Machine)", minutes: 5, sets: setsInStrong("2026-12-11 19:24:58"))
        try context.save()
        #expect(try BundledImport.newWorkouts(bundledCSV, container: container, defaults: defaults) == 8)
        let summary = try #require(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults))
        #expect(summary.workouts == 8 && summary.skipped == 1349 && summary.covered == 1)
        #expect(summary.text == "Added 8 workouts, skipped 1,349 already imported and 1 also logged in GymLog")
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: done())?.workouts == 0)
        #expect(try workouts(container).count == 1349 + 4 + 8)
        let names = try workouts(container).suffix(12).map(\.name)
        #expect(names.contains("Lateral Pulldown") && names.contains("Cable Face Pull (rear delts)") && !names.contains("Cable Row"))
    }

    // MARK: Edits while it runs

    /// A real store file and real threads: what he saves on the main context while the import runs stays.
    @Test(arguments: [0.05, 0.3, 0.8, 1.3], [true, false]) @MainActor
    func editsDuringTheImportWin(_ delay: Double, _ manual: Bool) async throws {
        let folder = URL.temporaryDirectory.appending(path: "race-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let container = try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: folder.appending(path: "a.store")))
        _ = try StrongCSVImporter.run(firstBundledCSV, context: ModelContext(container), timeZone: newYork)
        let defaults = try done(), main = container.mainContext
        let all = try main.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))
        let exercise = try #require(try main.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Lat Pulldown (Cable)" })
        // Its first workout, so that every later one gets other PR flags too.
        let set = try #require(all.first { $0.sortedEntries[0].exercise === exercise }).sortedEntries[0].sortedSets[0]
        let template = try #require(try main.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.sortedExercises.first?.exercise === exercise })
        let job = Task.detached {
            manual ? try await StrongCSVImporter.importCSV(bundledCSV, into: container, timeZone: newYork).workouts
                : try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts
        }
        try await Task.sleep(for: .seconds(delay))
        set.weight = 555
        exercise.name = "Pulldown"
        exercise.pinnedNote = "Seat 4"
        template.name = "My pulldown"
        try main.save()
        let setID = set.id, exerciseID = exercise.id, templateID = template.id
        #expect(try await job.value == 9)

        let fresh = ModelContext(container)
        #expect(try fresh.fetch(FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == setID })).first?.weight == 555)
        let stored = try #require(try fresh.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.id == exerciseID })).first)
        #expect(stored.name == "Pulldown" && stored.pinnedNote == "Seat 4")
        #expect(try fresh.fetch(FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == templateID })).first?.name == "My pulldown")
        #expect(try count(Workout.self, fresh) == 1358 && count(Exercise.self, fresh) == 21)
        #expect(stored.workoutEntries.contains { $0.workout?.startedAt == StrongColumns.dateFormatter(newYork).date(from: "2026-12-10 19:32:49") })
    }

    // MARK: Deletes while it runs

    /// A real store file with `csv` imported.
    private func phoneOnDisk(_ csv: String = firstBundledCSV) throws -> (container: ModelContainer, defaults: UserDefaults) {
        let folder = URL.temporaryDirectory.appending(path: "delete-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let container = try ModelContainer(for: GymStore.schema, configurations: GymStore.configuration(url: folder.appending(path: "a.store")))
        _ = try StrongCSVImporter.run(csv, context: ModelContext(container), timeZone: newYork)
        return (container, try done())
    }

    private final class Calls: @unchecked Sendable { var count = 0 }

    /// Runs `work` off the main thread. Each time it has fetched the workouts but not read them yet, up to `times`
    /// times, `change` runs and is saved on the main context: the moment that crashed the app.
    private func disturb<T: Sendable>(_ container: ModelContainer, times: Int = 1, _ change: @escaping @MainActor @Sendable (ModelContext) throws -> Void,
                                      during work: @escaping @Sendable () async throws -> T) async throws -> (result: Result<T, Error>, calls: Int) {
        let calls = Calls()
        let hook: @Sendable () -> Void = {
            calls.count += 1
            guard calls.count <= times else { return }
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    do {
                        try change(container.mainContext)
                        try container.mainContext.save()
                    } catch { Issue.record(error) }
                }
            }
        }
        let result = await Task.detached { try await StrongCSVImporter.$afterFetch.withValue(hook) { try await work() } }.result
        return (result, calls.count)
    }

    @MainActor private static func deleteOne(_ context: ModelContext) throws {
        context.delete(try #require(try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).dropFirst(20).first))
    }

    @Test func deletingAWorkoutDuringTheCount() async throws {
        let (container, defaults) = try phoneOnDisk()
        let (result, calls) = try await disturb(container, Self.deleteOne) {
            try BundledImport.newWorkouts(bundledCSV, container: container, defaults: defaults)
        }
        #expect(try result.get() == 9 && calls == 1)
        #expect(try workouts(container).count == 1348)
    }

    @Test func deletingAWorkoutDuringTheUpdate() async throws {
        let (container, defaults) = try phoneOnDisk()
        let gone = try workouts(container)[20].id
        let (result, calls) = try await disturb(container, Self.deleteOne) {
            try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts
        }
        #expect(try result.get() == 9 && calls == 2) // rehearsed again
        let after = try workouts(container)
        #expect(after.count == 1348 + 9 && Set(after.map(\.startedAt)).count == after.count && !after.contains { $0.id == gone })

        // The flags are those of a history without it.
        let clean = try GymStore.makeContainer(inMemory: true), context = ModelContext(clean)
        _ = try StrongCSVImporter.run(bundledCSV, context: context, timeZone: newYork)
        context.delete(try #require(try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).dropFirst(20).first))
        try context.save()
        Stats.computePRs(try Stats.finishedWorkouts(in: context))
        try context.save()
        #expect(try flags(workouts(container)) == flags(workouts(clean)))
        #expect(try templates(container) == templates(clean))

        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: done())?.workouts == 0)
        #expect(try workouts(container).count == 1348 + 9)
    }

    @Test func deletingEverythingDuringTheUpdate() async throws {
        let (container, defaults) = try phoneOnDisk()
        let (result, calls) = try await disturb(container, {
            try DataReset.deleteAll(context: $0, photosDirectory: URL.temporaryDirectory.appending(path: "none-\(UUID())"))
        }) { try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts }
        #expect(try result.get() == nil && calls == 2)
        #expect(try workouts(container).isEmpty)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try workouts(container).isEmpty)
    }

    /// Something is deleted during every rehearsal: it gives up with a message, and the next launch adds them.
    @Test func deletingDuringEveryRehearsalEnds() async throws {
        let few = firstBundledCSV.split(separator: "\n").prefix(400).joined(separator: "\n")
        let new = "\n2026-12-20 10:00:00,\"Legs\",10m,\"Leg Curls\",1,50.0,10.0,0,0.0,\"\",\"\",\n"
        let (container, defaults) = try phoneOnDisk(few)
        let before = try workouts(container).count
        let (result, calls) = try await disturb(container, times: .max, Self.deleteOne) {
            try await BundledImport.addNew(few + new, container: container, defaults: defaults)?.workouts
        }
        #expect(throws: StrongCSVImporter.Busy.self) { try result.get() }
        #expect(calls == 10)
        #expect(try workouts(container).count == before - 10)
        #expect(try await BundledImport.addNew(few + new, container: container, defaults: defaults)?.workouts == 1)
        #expect(try workouts(container).count == before - 10 + 1)
    }

    @Test func recomputingUnchangedFlagsWritesNothing() throws {
        let (container, _) = try phone(newYork)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        Stats.computePRs(try Stats.finishedWorkouts(in: context))
        #expect(context.changedModelsArray.isEmpty)
    }

    // MARK: Restored backup

    @Test func restoringAnEarlierBackupAfterTheUpdateChecksAgain() async throws {
        let (container, defaults) = try phone(newYork)
        let name = "bundle-restore-\(UUID())"
        let around = BackupSurroundings(photosDirectory: URL.temporaryDirectory.appending(path: name),
                                        sharedDefaults: try #require(UserDefaults(suiteName: name)), appDefaults: try #require(UserDefaults(suiteName: name + "-app")))
        let earlier = try BackupExport.payload(context: ModelContext(container), surroundings: around)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts == 9)
        BundledImport.checkFileAgain(defaults) // `BackupCenter.restore`
        try BackupRestore.apply(earlier, to: container, surroundings: around)
        #expect(try workouts(container).count == 1349)
        #expect(try BundledImport.newWorkouts(bundledCSV, container: container, defaults: defaults) == 9)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults)?.workouts == 9)
        #expect(try await BundledImport.addNew(bundledCSV, container: container, defaults: defaults) == nil)
        #expect(try workouts(container).count == 1358)
    }

    @Test func onlyPartlyCoveredWorkoutIsKept() throws {
        let context = try makeContext()
        let e = Exercise(name: "Leg Curls", category: .machine, bodyPart: .legs)
        context.insert(e)
        let start = StrongColumns.dateFormatter(newYork).date(from: "2026-12-10 10:05:00")!
        let w = Workout(name: "Mine", startedAt: start, endedAt: start.addingTimeInterval(600))
        context.insert(w)
        let entry = WorkoutExercise(order: 0, exercise: e)
        w.entries.append(entry)
        entry.sets.append(SetEntry(order: 0, weight: 50, reps: 10, completedAt: start.addingTimeInterval(30)))
        try context.save()
        let csv = header + "2026-12-10 10:00:00,A,20m,Leg Curls,1,50,10,0,0,,,\n2026-12-10 10:00:00,A,20m,Leg Press,1,90,10,0,0,,,\n"
        #expect(try StrongCSVImporter.run(csv, context: context, timeZone: newYork).workouts == 1)
    }
}
