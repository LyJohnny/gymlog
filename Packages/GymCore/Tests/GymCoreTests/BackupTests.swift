import Foundation
import SwiftData
import XCTest
@testable import GymCore

/// Backup and restore (iCloud backup, 2026-12-22): what is in the file, what a restore does, and every way it can go wrong.
final class BackupTests: XCTestCase {
    private var tmp: URL!
    private var suites: [String] = []

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "gymcore-backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }

    // MARK: Helpers

    /// One "phone": a store file, a photo folder and settings.
    private struct Phone {
        let container: ModelContainer
        let around: BackupSurroundings
        func payload() throws -> BackupPayload { try BackupExport.payload(of: container, surroundings: around) }
        func restore(_ p: BackupPayload) throws { try BackupRestore.apply(p, to: container, surroundings: around) }
    }

    private func defaults() throws -> UserDefaults {
        let name = "backup-test-\(UUID().uuidString)"
        suites.append(name)
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    private func phone(_ name: String, readOnly: Bool = false) throws -> Phone {
        let folder = tmp.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = ModelConfiguration(schema: GymStore.schema, url: folder.appending(path: "GymLog.store"), allowsSave: !readOnly)
        return Phone(container: try ModelContainer(for: GymStore.schema, configurations: config),
                     around: BackupSurroundings(photosDirectory: folder.appending(path: "ExercisePhotos"),
                                                sharedDefaults: try defaults(), appDefaults: try defaults()))
    }

    private let origin = BackupOrigin(createdAt: Date(timeIntervalSince1970: 1_798_000_000), appBuild: "9", deviceName: "Test iPhone",
                                      installID: "aaaa1111", sequence: 42)

    private func file(_ payload: BackupPayload = BackupPayload()) throws -> Data { try BackupFile.encode(payload, origin: origin) }

    /// Every field of every model set to something that is not its default.
    private func fillEverything(_ phone: Phone) throws {
        let c = ModelContext(phone.container)
        c.autosaveEnabled = false
        let bench = Exercise(name: "Bench \"Wide\" 💪", category: .barbell, bodyPart: .chest, notes: "elbows\nin", isCustom: true,
                             weightIncrement: 1.25, defaultRestSeconds: 95)
        bench.pinnedNote = "Seat 4, pin 7"
        bench.videoURL = "https://youtu.be/dQw4w9WgXcQ"
        try FileManager.default.createDirectory(at: phone.around.photosDirectory, withIntermediateDirectories: true)
        try Data([0xFF, 0xD8, 1, 2, 3]).write(to: phone.around.photosDirectory.appending(path: "p1.jpg"))
        bench.photoFileName = "p1.jpg"
        let row = Exercise(name: "Row", category: .cable, bodyPart: .back)
        row.libraryKey = "Seated Row (Cable)"
        c.insert(bench); c.insert(row)

        let template = WorkoutTemplate(name: "Push", folderName: "Folder A", notes: "tn", sortOrder: 3,
                                       createdAt: Date(timeIntervalSinceReferenceDate: 1234.56789), lastPerformedAt: Date(timeIntervalSinceReferenceDate: 99.1))
        c.insert(template)
        let te = TemplateExercise(order: 1, exercise: bench, notes: "ten")
        template.exercises.append(te)
        let ts = TemplateSet(order: 2, type: .drop, weight: 102.5, reps: 7, seconds: 33.3, restSeconds: 100)
        te.sets.append(ts)

        let done = Workout(name: "Done", startedAt: Date(timeIntervalSinceReferenceDate: 8e8 + 0.123), endedAt: Date(timeIntervalSinceReferenceDate: 8e8 + 4000.7),
                           notes: "wn", templateID: template.id)
        done.pausedSeconds = 12.5
        done.pauseSpans = [Date(timeIntervalSinceReferenceDate: 8e8 + 5), Date(timeIntervalSinceReferenceDate: 8e8 + 17.5)]
        done.resumedAt = Date(timeIntervalSinceReferenceDate: 8e8 + 17.5)
        c.insert(done)
        let we = WorkoutExercise(order: 1, exercise: bench, notes: "en")
        we.templateExerciseID = te.uid
        done.entries.append(we)
        let set = SetEntry(order: 1, type: .failure, weight: 0.1 + 0.2, reps: 9, distance: 1.5, seconds: 61.25, rpe: 8.5,
                           completedAt: Date(timeIntervalSinceReferenceDate: 8e8 + 100.5), restSeconds: 90, restTakenSeconds: 77)
        set.isWeightPR = true; set.isOneRMPR = true; set.isVolumePR = true; set.isRepPR = true
        set.templateSetID = ts.uid
        we.sets.append(set)
        let orphan = WorkoutExercise(order: 0, exercise: nil) // its exercise was deleted
        done.entries.append(orphan)

        // In progress, with one ticked and one open set, and a paused one.
        let active = Workout(name: "Active", startedAt: Date(timeIntervalSinceReferenceDate: 8.1e8))
        c.insert(active)
        let ae = WorkoutExercise(order: 0, exercise: row)
        active.entries.append(ae)
        ae.sets.append(SetEntry(order: 0, weight: 50, reps: 5, completedAt: Date(timeIntervalSinceReferenceDate: 8.1e8 + 60)))
        ae.sets.append(SetEntry(order: 1, type: .warmup))
        let paused = Workout(name: "Paused", startedAt: Date(timeIntervalSinceReferenceDate: 8.05e8))
        paused.pausedAt = Date(timeIntervalSinceReferenceDate: 8.05e8 + 600)
        c.insert(paused)
        c.insert(BodyMeasurement(kind: .height, value: 70.5, date: Date(timeIntervalSinceReferenceDate: 7e8)))
        try c.save()
        phone.around.sharedDefaults.set(150, forKey: AppSettings.Key.defaultRest)
        phone.around.sharedDefaults.set(false, forKey: AppSettings.Key.haptics)
        phone.around.sharedDefaults.set("Some Channel", forKey: ExerciseVideo.channelKey)
        phone.around.appDefaults.set("name", forKey: "templateSortV2")
        phone.around.appDefaults.set(true, forKey: "workoutMusclesCollapsed")
    }

    private func addWorkout(_ phone: Phone, name: String, exercise: String) throws {
        let c = ModelContext(phone.container)
        let e = try c.fetch(FetchDescriptor<Exercise>()).first { $0.name == exercise } ?? {
            let e = Exercise(name: exercise, category: .machine, bodyPart: .legs); c.insert(e); return e
        }()
        let w = Workout(name: name, startedAt: Date(timeIntervalSince1970: 1_797_000_000), endedAt: Date(timeIntervalSince1970: 1_797_000_900))
        c.insert(w)
        let we = WorkoutExercise(order: 0, exercise: e)
        w.entries.append(we)
        we.sets.append(SetEntry(order: 0, weight: 10, reps: 10, completedAt: w.startedAt))
        try c.save()
    }

    // MARK: Happy path

    func testEveryFieldSurvivesARoundTripToANewPhone() throws {
        let old = try phone("old")
        try fillEverything(old)
        let first = try old.payload()
        let new = try phone("new")
        try new.restore(try BackupFile.decode(try file(first)).payload)
        XCTAssertEqual(String(decoding: try new.payload().json(), as: UTF8.self), String(decoding: try first.json(), as: UTF8.self))
        // Spot checks on the models themselves, not only on our own export.
        let c = ModelContext(new.container)
        let e = try XCTUnwrap(try c.fetch(FetchDescriptor<Exercise>()).first { $0.isCustom })
        XCTAssertEqual(e.pinnedNote, "Seat 4, pin 7")
        XCTAssertEqual(e.workoutEntries.count, 1)
        XCTAssertEqual(e.templateEntries.count, 1)
        XCTAssertEqual(QuickSet.activeWorkout(in: c)?.name, "Active")
        XCTAssertEqual(try Data(contentsOf: new.around.photosDirectory.appending(path: "p1.jpg")), Data([0xFF, 0xD8, 1, 2, 3]))
        XCTAssertEqual(new.around.sharedDefaults.integer(forKey: AppSettings.Key.defaultRest), 150)
        XCTAssertEqual(new.around.appDefaults.string(forKey: "templateSortV2"), "name")
        // Counts on the label.
        let counts = first.counts
        XCTAssertEqual([counts.workouts, counts.unfinishedWorkouts, counts.sets, counts.exercises, counts.templates, counts.measurements, counts.photos],
                       [1, 2, 3, 2, 1, 1, 1])
    }

    /// A new stored property must be added to the backup too: this fails until it is (and `BackupFormat.version` raised).
    func testNoModelFieldIsMissingFromTheBackup() {
        let known: [String: Set<String>] = [
            "Exercise": ["id", "name", "categoryRaw", "bodyPartRaw", "notes", "isCustom", "weightIncrement", "defaultRestSeconds",
                         "photoFileName", "pinnedNote", "libraryKey", "videoURL", "workoutEntries", "templateEntries"],
            "WorkoutTemplate": ["id", "name", "folderName", "notes", "sortOrder", "createdAt", "lastPerformedAt", "exercises"],
            "TemplateExercise": ["uid", "order", "exercise", "template", "notes", "sets"],
            "TemplateSet": ["uid", "order", "typeRaw", "weight", "reps", "seconds", "restSeconds", "templateExercise"],
            "Workout": ["id", "name", "startedAt", "endedAt", "notes", "templateID", "pausedAt", "pausedSeconds", "pauseSpans", "resumedAt", "timeZoneID", "entries"],
            "WorkoutExercise": ["order", "exercise", "workout", "notes", "sets", "templateExerciseID"],
            "SetEntry": ["id", "order", "typeRaw", "weight", "reps", "distance", "seconds", "rpe", "completedAt", "restSeconds", "restTakenSeconds",
                         "isWeightPR", "isOneRMPR", "isVolumePR", "isRepPR", "workoutExercise", "templateSetID"],
            "BodyMeasurement": ["kindRaw", "value", "date"],
        ]
        let actual = Dictionary(uniqueKeysWithValues: GymStore.schema.entities.map {
            ($0.name, Set($0.attributes.map(\.name) + $0.relationships.map(\.name)))
        })
        XCTAssertEqual(actual, known)
    }

    /// His real history: export -> wipe -> restore -> export is identical, twice.
    func testRealHistoryWipeAndRestoreIsIdentical() throws {
        let p = try phone("real")
        let csv = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../data/strong_workouts.csv").standardizedFileURL, encoding: .utf8)
        let context = ModelContext(p.container)
        _ = try StrongCSVImporter.run(csv, context: context)
        try ExerciseLibrary.seed(into: context)
        let before = try p.payload()
        XCTAssertEqual(before.counts.workouts, 1358)
        XCTAssertGreaterThan(before.counts.sets, 5000)
        XCTAssertTrue(before.workouts.allSatisfy { $0.timeZoneID == TimeZone.current.identifier }, "import records its zone")
        let data = try file(before)
        print("[backup] real history: \(data.count) bytes, \(before.counts)")
        try DataReset.deleteAll(context: ModelContext(p.container), photosDirectory: p.around.photosDirectory)
        XCTAssertEqual(try p.payload().counts.workouts, 0)
        let decoded = try BackupFile.decode(data).payload
        let start = Date()
        try p.restore(decoded)
        print("[backup] restore took \(Date().timeIntervalSince(start)) s")
        XCTAssertTrue(try p.payload().json() == before.json(), "first restore differs")
        try p.restore(decoded)
        XCTAssertTrue(try p.payload().json() == before.json(), "second restore differs")
        let c = ModelContext(p.container)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<Workout>()), 1358)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<SetEntry>()), before.counts.sets)
        XCTAssertEqual(try ExerciseLibrary.seed(into: c), 0, "seeding after a restore adds nothing")
        // The bundled import after a restore adds nothing either.
        XCTAssertEqual(try StrongCSVImporter.run(csv, context: c).workouts, 0)
    }

    // MARK: Restore replaces

    func testRestoreReplacesAndNeverDuplicatesExercises() throws {
        let old = try phone("old")
        try addWorkout(old, name: "From backup", exercise: "Leg Press")
        let backup = try old.payload()
        let p = try phone("p")
        try addWorkout(p, name: "Local only", exercise: "Leg Press")
        try addWorkout(p, name: "Local only 2", exercise: "Only Here")
        try FileManager.default.createDirectory(at: p.around.photosDirectory, withIntermediateDirectories: true)
        try Data([1]).write(to: p.around.photosDirectory.appending(path: "old.jpg"))
        p.around.sharedDefaults.set(6, forKey: AppSettings.Key.weeklyGoal)
        for _ in 0..<2 {
            try p.restore(backup)
            let c = ModelContext(p.container)
            XCTAssertEqual(try c.fetch(FetchDescriptor<Workout>()).map(\.name), ["From backup"])
            XCTAssertEqual(try c.fetch(FetchDescriptor<Exercise>()).map(\.name), ["Leg Press"])
            XCTAssertEqual(try c.fetchCount(FetchDescriptor<WorkoutExercise>()), 1)
            XCTAssertEqual(try c.fetchCount(FetchDescriptor<SetEntry>()), 1)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: p.around.photosDirectory.appending(path: "old.jpg").path))
        XCTAssertNil(p.around.sharedDefaults.object(forKey: AppSettings.Key.weeklyGoal).flatMap { $0 as? Int == 6 ? $0 : nil })
    }

    func testEmptyStoreRoundTrip() throws {
        let p = try phone("p")
        let empty = try p.payload()
        XCTAssertEqual(empty.counts, BackupCounts())
        try addWorkout(p, name: "x", exercise: "y")
        try p.restore(try BackupFile.decode(try file(empty)).payload)
        XCTAssertEqual(try p.payload().counts, BackupCounts())
    }

    /// The save fails: the old data, settings and photos are all still there.
    func testFailedRestoreChangesNothing() throws {
        let source = try phone("source")
        try fillEverything(source)
        let backup = try source.payload()
        try addWorkout(try phone("p"), name: "Mine", exercise: "Leg Press")
        let p = try phone("p", readOnly: true)
        p.around.sharedDefaults.set(6, forKey: AppSettings.Key.weeklyGoal)
        let before = try p.payload().json()
        XCTAssertThrowsError(try p.restore(backup))
        XCTAssertEqual(try p.payload().json(), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: p.around.photosDirectory.appending(path: "p1.jpg").path))
    }

    func testPhotoNamesCannotLeaveThePhotoFolder() throws {
        let p = try phone("p")
        var evil = BackupPayload()
        evil.photos = ["../escaped.jpg": Data([1]), ".hidden": Data([1]), "": Data([1])]
        try p.restore(evil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appending(path: "p/escaped.jpg").path))
    }

    /// A backup taken while the app keeps the store open and has just saved (data still in the -wal).
    func testLiveStoreCopyIncludesTheLatestSave() throws {
        let p = try phone("p")
        for i in 0..<5 {
            try addWorkout(p, name: "w\(i)", exercise: "e")
            XCTAssertEqual(try p.payload().counts.workouts, i + 1)
        }
    }

    // MARK: Bad files

    func testDamagedFilesAreRefused() throws {
        let p = try phone("p")
        try fillEverything(p)
        let good = try file(try p.payload())
        XCTAssertNoThrow(try BackupFile.decode(good))
        for cut in [good.count - 1, good.count / 2, 40, 14] {
            XCTAssertThrowsError(try BackupFile.decode(good.prefix(cut)), "cut at \(cut)") { XCTAssertEqual($0 as? BackupError, .damaged) }
        }
        var flipped = good
        flipped[flipped.count - 20] ^= 0xFF
        XCTAssertThrowsError(try BackupFile.decode(flipped)) { XCTAssertEqual($0 as? BackupError, .damaged) }
        // Readable JSON that isn't what was written: only the checksum can tell.
        let sum = try BackupFile.manifest(in: good).payloadSHA256
        var wrongSum = good
        wrongSum.replaceSubrange(try XCTUnwrap(good.range(of: Data(sum.utf8))), with: Data(String(repeating: "0", count: 64).utf8))
        XCTAssertThrowsError(try BackupFile.decode(wrongSum)) { XCTAssertEqual($0 as? BackupError, .damaged) }
        for junk in [Data(), Data("hello".utf8), Data(repeating: 0, count: 5000)] {
            XCTAssertThrowsError(try BackupFile.decode(junk)) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        }
    }

    func testNewerFormatIsRefusedPolitely() throws {
        let newer = try BackupFile.encode(BackupPayload(), origin: origin, formatVersion: BackupFormat.version + 1)
        XCTAssertThrowsError(try BackupFile.decode(newer)) {
            XCTAssertEqual($0 as? BackupError, .newerVersion(BackupFormat.version + 1))
            XCTAssertTrue($0.localizedDescription.contains("Update the app"))
        }
        // Even when nothing but the version is familiar.
        XCTAssertThrowsError(try BackupFile.decode(Data("GYMLOG-BACKUP\n{\"formatVersion\":7,\"new\":[]}\nxyz".utf8))) {
            XCTAssertEqual($0 as? BackupError, .newerVersion(7))
        }
    }

    // MARK: Folder

    private var sequence = 0
    /// Each call is the next backup of the installation.
    private func name(_ date: Date, _ workouts: Int = 10, _ install: String = "aaaa1111", _ kind: BackupKind = .regular) -> BackupName {
        sequence += 1
        return BackupName(createdAt: date, workouts: workouts, sequence: sequence, installID: install, kind: kind)
    }

    func testFileNameRoundTrip() {
        let n = name(Date(timeIntervalSince1970: 1_798_000_000), 1351)
        XCTAssertEqual(BackupName(fileName: n.fileName), n)
        XCTAssertTrue(n.fileName.hasSuffix(" 1351 workouts no1 aaaa1111.gymlogbackup"), n.fileName)
        for kind in [BackupKind.beforeDelete, .beforeRestore] {
            let pinned = name(Date(timeIntervalSince1970: 1_798_000_000), 1351, "aaaa1111", kind)
            XCTAssertEqual(BackupName(fileName: pinned.fileName), pinned, pinned.fileName)
        }
        for bad in ["notes.txt", "GymLog.gymlogbackup", "GymLog x y z workouts a.gymlogbackup", n.fileName + ".icloud"] {
            XCTAssertNil(BackupName(fileName: bad), bad)
        }
    }

    func testWriteListRead() throws {
        let folder = BackupFolder(tmp.appending(path: "cloud"))
        XCTAssertEqual(folder.entries(), [])
        let data = try file()
        let entry = try folder.write(data, name: name(origin.createdAt))
        XCTAssertEqual(folder.entries().map(\.name), [entry.name])
        XCTAssertEqual(try folder.read(folder.entries()[0]), data)
        // The same name again: replaced, not an error.
        try folder.write(data, name: entry.name)
        XCTAssertEqual(folder.entries().count, 1)
    }

    func testInterruptedWriteLeavesThePreviousBackupAlone() throws {
        let folder = BackupFolder(tmp.appending(path: "cloud"))
        let good = try file()
        try folder.write(good, name: name(Date(timeIntervalSince1970: 1_000_000)))
        struct Crash: Error {}
        XCTAssertThrowsError(try folder.write(good, name: name(Date(timeIntervalSince1970: 2_000_000))) { _ in throw Crash() })
        // Half the file reached the disk: caught by reading it back.
        XCTAssertThrowsError(try folder.write(good, name: name(Date(timeIntervalSince1970: 3_000_000))) {
            try good.prefix(good.count / 2).write(to: $0)
        }) { XCTAssertEqual($0 as? BackupError, .verificationFailed) }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.url.path)
        XCTAssertEqual(files.count, 1, "\(files)")
        XCTAssertEqual(try folder.read(folder.entries()[0]), good)
    }

    func testUnwritableFolderFails() throws {
        let blocked = tmp.appending(path: "file")
        try Data([1]).write(to: blocked)
        XCTAssertThrowsError(try BackupFolder(blocked).write(try file(), name: name(Date())))
    }

    func testStuckCoordinationTimesOut() throws {
        let folder = BackupFolder(tmp.appending(path: "cloud"), timeout: 0.5)
        let entry = try folder.write(try file(), name: name(origin.createdAt))
        let holding = expectation(description: "holding"), release = DispatchSemaphore(value: 0), released = expectation(description: "released")
        DispatchQueue.global().async {
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: entry.url, options: [], error: nil) { _ in
                holding.fulfill()
                release.wait()
            }
            released.fulfill()
        }
        wait(for: [holding], timeout: 5)
        let start = Date()
        XCTAssertThrowsError(try folder.read(entry)) { XCTAssertEqual($0 as? BackupError, .timedOut) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        release.signal()
        wait(for: [released], timeout: 5)
    }

    // MARK: Retention

    private func entries(_ names: [BackupName]) -> [BackupEntry] {
        names.map { BackupEntry(url: tmp.appending(path: "\($0.sequence)-\($0.installID)"), name: $0) }
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    /// What is left after `names` were written one by one, each at its own date (or at `now`).
    private func keptAfterWriting(_ names: [BackupName], now: Date? = nil) -> [BackupName] {
        var kept: [BackupName] = []
        for n in names {
            kept.append(n)
            let gone = Set(BackupRetention.toDelete(entries(kept), justWritten: n, now: now ?? n.createdAt).map(\.name))
            kept.removeAll { gone.contains($0) }
        }
        return kept
    }

    func testKeepsFivePlusOnePerMonthForSixMonths() {
        var names: [BackupName] = []
        for m in 1...12 { for d in [3, 10, 17, 24] { names.append(name(day(2026, m, d), names.count + 1)) } }
        names.append(name(day(2026, 12, 25), names.count + 1))
        XCTAssertEqual(keptAfterWriting(names).map(\.createdAt),
                       [day(2026, 6, 24), day(2026, 7, 24), day(2026, 8, 24), day(2026, 9, 24), day(2026, 10, 24), day(2026, 11, 24),
                        day(2026, 12, 3), day(2026, 12, 10), day(2026, 12, 17), day(2026, 12, 24), day(2026, 12, 25)])
    }

    /// The verifier's case: delete everything, then one backup per new workout. The full history used to be gone after 5.
    func testSmallBackupsNeverPushOutTheFullHistory() {
        for pin in [true, false] {
            var names = [name(day(2026, 12, 20), 1350), name(day(2026, 12, 21), 1351)]
            if pin { names.append(name(day(2026, 12, 22), 1351, "aaaa1111", .beforeDelete)) }
            for n in 0...30 { names.append(name(day(2026, 12, 22).addingTimeInterval(Double(n + 1) * 60), n)) }
            let kept = keptAfterWriting(names)
            XCTAssertEqual(kept.map(\.workouts).max(), 1351)
            XCTAssertEqual(kept.filter { !$0.kind.isPinned }.suffix(5).map(\.workouts), [26, 27, 28, 29, 30])
            // Still there years later.
            let later = keptAfterWriting(kept + (1...20).map { name(day(2029, 5, $0), 40 + $0) })
            XCTAssertEqual(later.map(\.workouts).max(), 1351)
        }
    }

    func testPinnedBackupsDontUseTheFiveSlotsAndThreeStay() {
        let regular = (1...5).map { name(day(2026, 12, $0), 10 + $0) }
        let pinned = (6...10).map { name(day(2026, 12, $0), 5, "aaaa1111", .beforeRestore) }
        XCTAssertEqual(keptAfterWriting(regular + pinned), regular + pinned.suffix(3))
    }

    func testBackupsBeforeAnUpdateHaveTheirOwnSlot() {
        let regular = (1...5).map { name(day(2026, 12, $0), 100 + $0) }
        let deletes = (6...8).map { name(day(2026, 12, $0), 5, "aaaa1111", .beforeDelete) }
        let imports = (9...12).map { name(day(2026, 12, $0), 6, "aaaa1111", .beforeImport) }
        XCTAssertEqual(keptAfterWriting(regular + deletes + imports), regular + deletes + imports.suffix(1))
    }

    func testAnotherInstallsBackupsAreNeverPruned() {
        let old = (1...9).map { name(day(2026, 12, $0), 1400, "01dph0ne") }
        let new = (10...20).map { name(day(2026, 12, $0), $0, "bbbb2222") }
        let gone = BackupRetention.toDelete(entries(old + new), justWritten: new.last!, now: day(2026, 12, 20))
        XCTAssertEqual(Set(gone.map(\.name.installID)), ["bbbb2222"])
        XCTAssertEqual(gone.count, 6)
    }

    /// The clock was once years ahead: those files used to hold the newest slots for good, and were offered first.
    func testFutureDatedBackupsAgeOutAndAreNotOfferedFirst() {
        let future = (1...6).map { name(day(2030, 1, $0), 10) }
        let real = (1...8).map { name(day(2026, 12, $0), 100 + $0) }
        let now = day(2026, 12, 8)
        let kept = keptAfterWriting(future + real, now: now)
        XCTAssertEqual(kept, Array(real.suffix(5)))
        XCTAssertEqual(BackupFolder.sorted(entries(future + real), now: now).map(\.name), (future + real).reversed())
        XCTAssertEqual(BackupFolder.offer(entries(future + real), now: now)?.newest.name, real.last)
        // Another phone's future-dated file, then a real one from this phone made "after" it.
        let other = name(day(2031, 1, 1), 3, "01dph0ne"), otherLater = name(day(2026, 12, 2), 4, "01dph0ne")
        XCTAssertEqual(BackupFolder.sorted(entries([other, otherLater] + real), now: now).first?.name, real.last)
    }

    /// The clock was once behind: the order still follows the sequence.
    func testPastDatedBackupKeepsItsPlace() {
        let names = [name(day(2026, 12, 1)), name(day(2001, 1, 1)), name(day(2026, 12, 2))]
        XCTAssertEqual(BackupFolder.sorted(entries(names), now: day(2026, 12, 3)).map(\.name), names.reversed())
    }

    func testOfferShowsTheLargestOnlyWhenItHoldsClearlyMore() throws {
        let now = day(2026, 12, 22)
        XCTAssertNil(BackupFolder.offer([], now: now))
        func offer(_ counts: [Int]) throws -> [Int?] {
            let o = try XCTUnwrap(BackupFolder.offer(entries(counts.enumerated().map { name(day(2026, 12, $0.offset + 1), $0.element) }), now: now))
            return [o.newest.name.workouts, o.largest?.name.workouts]
        }
        XCTAssertEqual(try offer([1351, 0, 5]), [5, 1351])
        XCTAssertEqual(try offer([1351, 0]), [1351, nil], "an empty backup is never the default")
        XCTAssertEqual(try offer([1351, 1340]), [1340, nil], "a few deleted on purpose")
        XCTAssertEqual(try offer([4, 2]), [2, nil])
        XCTAssertEqual(try offer([0]), [0, nil])
    }

    /// Random use, clock jumps included: the largest history among the backups never gets smaller, the newest state is
    /// always there, and the folder stays small.
    func testRandomHistoriesNeverLoseTheLargestBackup() {
        struct Random: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 29) }
        }
        for seed in 1...150 {
            var random = Random(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
            var now = day(2026, 12, 22), count = Int.random(in: 0...1500, using: &random), seq = 0
            var kept: [BackupName] = [], log: [String] = []
            func write(_ kind: BackupKind = .regular) {
                seq += 1
                let n = BackupName(createdAt: now, workouts: count, sequence: seq, installID: "aaaa1111", kind: kind)
                let before = kept.map(\.workouts).max() ?? 0
                kept.append(n)
                let gone = Set(BackupRetention.toDelete(entries(kept), justWritten: n, now: now).map(\.name))
                kept.removeAll { gone.contains($0) }
                XCTAssertGreaterThanOrEqual(kept.map(\.workouts).max() ?? 0, max(before, count), "seed \(seed): \(log.suffix(12))")
                XCTAssertTrue(kept.contains(n))
                XCTAssertLessThanOrEqual(kept.count, 16)
            }
            for _ in 0..<150 {
                now += Double.random(in: 1...200_000, using: &random)
                switch Int.random(in: 0..<20, using: &random) {
                case 0: log.append("delete all"); if count > 0 { write(.beforeDelete) }; count = 0
                case 1: log.append("restore"); if count > 0 { write(.beforeRestore) }; count = kept.randomElement(using: &random)?.workouts ?? count
                case 2: log.append("clock jump"); now += Double.random(in: -3e8...3e8, using: &random)
                case 3...6: log.append("back up now")
                default: log.append("workout"); count += 1
                }
                write()
            }
        }
    }

    // MARK: Status and runner

    func testFailureBannerOncePerDayAndNoteUntilSuccess() throws {
        let d = try defaults()
        var s = BackupStatus.load(d)
        XCTAssertEqual(BackupStatus.load(d).installID, s.installID)
        XCTAssertTrue(s.needsBackupAtLaunch(cloudAvailable: false), "never backed up")
        XCTAssertTrue(s.failed("a", now: day(2026, 12, 22)))
        XCTAssertFalse(s.failed("b", now: day(2026, 12, 22).addingTimeInterval(3600)))
        s.save(d)
        s = BackupStatus.load(d)
        XCTAssertEqual(s.failure?.message, "b")
        s.dismissFailure()
        XCTAssertFalse(s.failed("c", now: day(2026, 12, 22).addingTimeInterval(7200)), "closing the note doesn't re-arm the banner")
        XCTAssertTrue(s.failed("d", now: day(2026, 12, 23)))
        s.succeeded(.init(date: Date(), bytes: 1, workouts: 1, inCloud: true, fileName: "f"))
        XCTAssertNil(s.failure)
        XCTAssertFalse(s.needsBackupAtLaunch(cloudAvailable: true))
        s.markDue()
        XCTAssertTrue(s.needsBackupAtLaunch(cloudAvailable: true))
        s.succeeded(.init(date: Date(), bytes: 1, workouts: 1, inCloud: false, fileName: "f"))
        XCTAssertTrue(s.needsBackupAtLaunch(cloudAvailable: true), "only on this phone, iCloud is back")
        XCTAssertFalse(s.needsBackupAtLaunch(cloudAvailable: false))
    }

    func testSequenceNumbersNeverRepeatAcrossLaunches() throws {
        let d = try defaults()
        var s = BackupStatus.load(d)
        XCTAssertEqual([s.takeSequence(), s.takeSequence()], [1, 2])
        s.save(d)
        s = BackupStatus.load(d)
        XCTAssertEqual(s.takeSequence(), 3)
    }

    func testChangesAreBackedUpAtMostEveryTenMinutes() {
        var t = ChangeBackupThrottle()
        let start = day(2026, 12, 22)
        XCTAssertEqual(t.changed(now: start), start + 20)
        XCTAssertNil(t.changed(now: start + 5), "one armed run covers the burst")
        t.started(now: start + 20)
        XCTAssertFalse(t.isPending)
        XCTAssertEqual(t.changed(now: start + 30), start + 620)
        t.started(now: start + 40) // left the app, or finished a workout
        XCTAssertFalse(t.isPending)
        XCTAssertEqual(t.changed(now: start + 5000), start + 5020)
        t.started(now: start + 5020)
        XCTAssertEqual(t.changed(now: start), start + 20, "clock set back: no wait for the old time")
    }

    /// Rows without a parent, which no cascade reaches, are gone too after "Delete all data" and after a restore.
    func testDetachedRowsAreDeleted() throws {
        let p = try phone("p")
        func addDetached() throws {
            let c = ModelContext(p.container)
            let e = try c.fetch(FetchDescriptor<Exercise>()).first ?? Exercise(name: "E", category: .machine, bodyPart: .legs)
            c.insert(e)
            c.insert(WorkoutExercise(order: 0, exercise: e))
            c.insert(TemplateExercise(order: 0, exercise: e))
            c.insert(SetEntry(order: 0, weight: 1, reps: 1))
            c.insert(TemplateSet(order: 0))
            try c.save()
        }
        func left() throws -> [Int] {
            let c = ModelContext(p.container)
            return [try c.fetchCount(FetchDescriptor<WorkoutExercise>()), try c.fetchCount(FetchDescriptor<TemplateExercise>()),
                    try c.fetchCount(FetchDescriptor<SetEntry>()), try c.fetchCount(FetchDescriptor<TemplateSet>())]
        }
        try addDetached()
        XCTAssertEqual(try left(), [1, 1, 1, 1])
        try DataReset.deleteAll(context: ModelContext(p.container), photosDirectory: p.around.photosDirectory)
        XCTAssertEqual(try left(), [0, 0, 0, 0])
        try addDetached()
        try p.restore(BackupPayload())
        XCTAssertEqual(try left(), [0, 0, 0, 0])
    }

    /// Buttons on a card or notification from before a restore or "Delete all data": nothing to act on, nothing changed.
    /// The same buttons work when the restored data holds that very workout in progress.
    func testLockScreenActionsAfterRestoreAndDeleteAll() throws {
        let p = try phone("p"), timers = RestTimerStore(defaults: try defaults())
        let c = ModelContext(p.container)
        let e = Exercise(name: "Leg Press", category: .machine, bodyPart: .legs)
        c.insert(e)
        let w = Workout(name: "Now", startedAt: Date(timeIntervalSince1970: 1_797_000_000))
        c.insert(w)
        let entry = WorkoutExercise(order: 0, exercise: e)
        w.entries.append(entry)
        for i in 0..<2 { entry.sets.append(SetEntry(order: i, weight: 50, reps: 5, restSeconds: 60)) }
        try c.save()
        let id = entry.sortedSets[0].id
        let withWorkout = try p.payload()
        let info: [AnyHashable: Any] = ["nextSet": id.uuidString]
        func done(_ info: [AnyHashable: Any]) throws -> Bool {
            try RestNotice.perform(RestNotice.doneAction, userInfo: info, in: ModelContext(p.container), store: timers)
        }

        try DataReset.deleteAll(context: ModelContext(p.container), photosDirectory: p.around.photosDirectory)
        XCTAssertFalse(try done(info))
        XCTAssertNil(timers.load())
        XCTAssertEqual(try p.payload().counts.sets, 0)

        try p.restore(BackupPayload())
        XCTAssertFalse(try done(info))
        XCTAssertNil(timers.load())

        try p.restore(withWorkout)
        XCTAssertTrue(try done(info))
        XCTAssertEqual(timers.load()?.setID, id)
        XCTAssertEqual(try p.payload().workouts[0].exercises[0].sets.map { $0.completedAt != nil }, [true, false])
    }

    /// Killed right after a first-launch restore saved, before the flag: no question, no bundled import on top.
    func testFirstLaunchIsSettledOnceTheStoreHasWorkouts() throws {
        let p = try phone("p"), d = try defaults()
        let c = ModelContext(p.container)
        try ExerciseLibrary.seed(into: c)
        XCTAssertTrue(BundledImport.needsChoice(d, context: c))
        try addWorkout(p, name: "Restored", exercise: "Leg Press")
        XCTAssertFalse(BundledImport.needsChoice(d, context: ModelContext(p.container)))
        XCTAssertTrue(BundledImport.isDone(d), "and it is remembered")
        // An import that was started is finished instead.
        let started = try defaults()
        BundledImport.markStarted(started)
        XCTAssertFalse(BundledImport.needsChoice(started, context: ModelContext(p.container)))
        XCTAssertFalse(BundledImport.isDone(started))
    }

    func testTwoRequestsAtOnceNeverOverlapAndCoverTheLastOne() async {
        actor Log {
            var inFlight = 0, most = 0, runs = 0
            func begin() { inFlight += 1; most = max(most, inFlight); runs += 1 }
            func end() { inFlight -= 1 }
        }
        let log = Log()
        let runner = BackupRunner {
            await log.begin()
            try? await Task.sleep(for: .milliseconds(100))
            await log.end()
        }
        await withTaskGroup(of: Void.self) { group in for _ in 0..<20 { group.addTask { await runner.request() } } }
        let most = await log.most, runs = await log.runs
        XCTAssertEqual(most, 1)
        XCTAssertEqual(runs, 2, "20 requests: the running one plus one more")
        await runner.request() // usable again afterwards
        let after = await log.runs
        XCTAssertEqual(after, 3)
    }
}
