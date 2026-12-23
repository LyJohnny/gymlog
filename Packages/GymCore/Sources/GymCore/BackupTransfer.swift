import Foundation
import SQLite3
import SwiftData

/// Where the things outside the store live (settings, exercise photos).
public struct BackupSurroundings: @unchecked Sendable {
    public var photosDirectory: URL
    public var sharedDefaults: UserDefaults
    public var appDefaults: UserDefaults

    public init(photosDirectory: URL, sharedDefaults: UserDefaults = GymStore.sharedDefaults, appDefaults: UserDefaults = .standard) {
        self.photosDirectory = photosDirectory
        self.sharedDefaults = sharedDefaults
        self.appDefaults = appDefaults
    }
}

/// Reads the store into a `BackupPayload`.
public enum BackupExport {
    /// For a live store: works on a private copy of the file. The app keeps running (and deleting workouts) while a
    /// backup is made; reading the live store could mix two moments or touch a model deleted halfway.
    public static func payload(of container: ModelContainer, surroundings: BackupSurroundings) throws -> BackupPayload {
        guard let config = container.configurations.first, !config.isStoredInMemoryOnly else {
            return try payload(context: ModelContext(container), surroundings: surroundings)
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "backup-copy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "copy.store")
        try copyStore(config.url, to: copy)
        let copied = try ModelContainer(for: GymStore.schema, configurations: ModelConfiguration(schema: GymStore.schema, url: copy))
        return try payload(context: ModelContext(copied), surroundings: surroundings)
    }

    /// One consistent file, including what is still in the `-wal`, while the app has the store open.
    static func copyStore(_ store: URL, to copy: URL) throws {
        var db: OpaquePointer?, statement: OpaquePointer?
        defer { sqlite3_finalize(statement); sqlite3_close(db) }
        func fail() -> NSError {
            NSError(domain: "GymLogBackup", code: Int(sqlite3_errcode(db)),
                    userInfo: [NSLocalizedDescriptionKey: "Couldn't copy the data file: \(String(cString: sqlite3_errmsg(db)))"])
        }
        guard sqlite3_open_v2(store.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw fail() }
        sqlite3_busy_timeout(db, 5000)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_prepare_v2(db, "VACUUM INTO ?", -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, copy.path, -1, transient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else { throw fail() }
    }

    /// Everything `context` can see, in a fixed order so the same data always gives the same bytes.
    public static func payload(context: ModelContext, surroundings: BackupSurroundings) throws -> BackupPayload {
        var out = BackupPayload()
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        out.exercises = exercises.map {
            .init(id: $0.id, name: $0.name, category: $0.categoryRaw, bodyPart: $0.bodyPartRaw, notes: $0.notes,
                  isCustom: $0.isCustom, weightIncrement: $0.weightIncrement, defaultRestSeconds: $0.defaultRestSeconds,
                  photoFileName: $0.photoFileName, pinnedNote: $0.pinnedNote, libraryKey: $0.libraryKey, videoURL: $0.videoURL)
        }.sorted { $0.name < $1.name }

        out.templates = try context.fetch(FetchDescriptor<WorkoutTemplate>()).map { t in
            .init(id: t.id, name: t.name, folderName: t.folderName, notes: t.notes, sortOrder: t.sortOrder,
                  createdAt: t.createdAt, lastPerformedAt: t.lastPerformedAt,
                  exercises: t.exercises.map { e in
                      .init(uid: e.uid, order: e.order, exercise: e.exercise?.name, notes: e.notes,
                            sets: e.sets.map {
                                .init(uid: $0.uid, order: $0.order, type: $0.typeRaw, weight: $0.weight, reps: $0.reps,
                                      seconds: $0.seconds, restSeconds: $0.restSeconds)
                            }.sorted { ($0.order, $0.uid?.uuidString ?? "") < ($1.order, $1.uid?.uuidString ?? "") })
                  }.sorted { ($0.order, $0.uid?.uuidString ?? "") < ($1.order, $1.uid?.uuidString ?? "") })
        }.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }

        out.workouts = try context.fetch(FetchDescriptor<Workout>()).map { w in
            .init(id: w.id, name: w.name, startedAt: w.startedAt, endedAt: w.endedAt, notes: w.notes, templateID: w.templateID,
                  pausedAt: w.pausedAt, pausedSeconds: w.pausedSeconds, pauseSpans: w.pauseSpans, resumedAt: w.resumedAt,
                  exercises: w.entries.map { e in
                      .init(order: e.order, exercise: e.exercise?.name, notes: e.notes, templateExerciseID: e.templateExerciseID,
                            sets: e.sets.map {
                                .init(id: $0.id, order: $0.order, type: $0.typeRaw, weight: $0.weight, reps: $0.reps,
                                      distance: $0.distance, seconds: $0.seconds, rpe: $0.rpe, completedAt: $0.completedAt,
                                      restSeconds: $0.restSeconds, restTakenSeconds: $0.restTakenSeconds,
                                      isWeightPR: $0.isWeightPR, isOneRMPR: $0.isOneRMPR, isVolumePR: $0.isVolumePR,
                                      isRepPR: $0.isRepPR, templateSetID: $0.templateSetID)
                            }.sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) })
                  }.sorted { ($0.order, $0.sets.first?.id.uuidString ?? "") < ($1.order, $1.sets.first?.id.uuidString ?? "") })
        }.sorted { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }

        out.measurements = try context.fetch(FetchDescriptor<BodyMeasurement>())
            .map { .init(kind: $0.kindRaw, value: $0.value, date: $0.date) }
            .sorted { ($0.date, $0.kind, $0.value) < ($1.date, $1.kind, $1.value) }

        out.settings = BackupSettings.read(shared: surroundings.sharedDefaults, app: surroundings.appDefaults)
        for name in Set(out.exercises.compactMap(\.photoFileName)) where BackupRestore.isPlainFileName(name) {
            let url = surroundings.photosDirectory.appending(path: name)
            // A photo that is already gone from the phone can't be saved; one that is there but unreadable is an error.
            if FileManager.default.fileExists(atPath: url.path) { out.photos[name] = try Data(contentsOf: url) }
        }
        return out
    }
}

/// Makes the store, settings and photos exactly what a `BackupPayload` says. Replaces, never merges, so running it
/// twice gives the same result as once.
public enum BackupRestore {
    /// All model changes go to disk in ONE save: killed or failing at any point, the store holds either the old data
    /// or the new. Photos are written before that save and old ones deleted after it, so the store never points at a
    /// photo that isn't there. Exercises already in the store are updated in place (their names are unique).
    /// Call off the main thread, with no screen showing models from `container` (they are deleted here).
    public static func apply(_ payload: BackupPayload, to container: ModelContainer, surroundings: BackupSurroundings,
                             progress: (Double) -> Void = { _ in }) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let photosDirectory = surroundings.photosDirectory
        let fm = FileManager.default

        var written: [URL] = []
        do {
            let photos = payload.photos.filter { isPlainFileName($0.key) }
            if !photos.isEmpty { try fm.createDirectory(at: photosDirectory, withIntermediateDirectories: true) }
            for (name, data) in photos {
                let url = photosDirectory.appending(path: name)
                if (try? Data(contentsOf: url)) == data { continue }
                if !fm.fileExists(atPath: url.path) { written.append(url) }
                try data.write(to: url, options: .atomic)
            }

            for workout in try context.fetch(FetchDescriptor<Workout>()) { context.delete(workout) }
            for template in try context.fetch(FetchDescriptor<WorkoutTemplate>()) { context.delete(template) }
            for measurement in try context.fetch(FetchDescriptor<BodyMeasurement>()) { context.delete(measurement) }
            progress(0.1)

            let exercises = try restoreExercises(payload.exercises, context: context)
            restoreTemplates(payload.templates, exercises: exercises, context: context)
            for m in payload.measurements {
                let measurement = BodyMeasurement(kind: .bodyWeight, value: m.value, date: m.date)
                measurement.kindRaw = m.kind
                context.insert(measurement)
            }
            progress(0.2)
            for (i, w) in payload.workouts.enumerated() {
                restoreWorkout(w, exercises: exercises, context: context)
                if i % 50 == 0 { progress(0.2 + 0.5 * Double(i) / Double(payload.workouts.count)) }
            }
            progress(0.7)
            try context.save()
        } catch {
            context.rollback()
            for url in written { try? fm.removeItem(at: url) }
            throw error
        }

        BackupSettings.write(payload.settings, shared: surroundings.sharedDefaults, app: surroundings.appDefaults)
        let wanted = Set(payload.exercises.compactMap(\.photoFileName))
        for file in (try? fm.contentsOfDirectory(at: photosDirectory, includingPropertiesForKeys: nil)) ?? []
        where !wanted.contains(file.lastPathComponent) {
            try? fm.removeItem(at: file)
        }
        progress(1)
    }

    /// A name from a file must stay inside the photo folder.
    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }

    private static func restoreExercises(_ items: [BackupPayload.ExerciseItem], context: ModelContext) throws -> [String: Exercise] {
        var byName = Dictionary(try context.fetch(FetchDescriptor<Exercise>()).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let wanted = Set(items.map(\.name))
        for (name, exercise) in byName where !wanted.contains(name) {
            context.delete(exercise)
            byName[name] = nil
        }
        for item in items {
            let e = byName[item.name] ?? {
                let new = Exercise(name: item.name, category: .machine, bodyPart: .other)
                context.insert(new)
                byName[item.name] = new
                return new
            }()
            e.id = item.id
            e.categoryRaw = item.category
            e.bodyPartRaw = item.bodyPart
            e.notes = item.notes
            e.isCustom = item.isCustom
            e.weightIncrement = item.weightIncrement
            e.defaultRestSeconds = item.defaultRestSeconds
            e.photoFileName = item.photoFileName
            e.pinnedNote = item.pinnedNote
            e.libraryKey = item.libraryKey
            e.videoURL = item.videoURL
        }
        return byName
    }

    private static func restoreTemplates(_ items: [BackupPayload.TemplateItem], exercises: [String: Exercise], context: ModelContext) {
        for t in items {
            let template = WorkoutTemplate(name: t.name, folderName: t.folderName, notes: t.notes, sortOrder: t.sortOrder,
                                           createdAt: t.createdAt, lastPerformedAt: t.lastPerformedAt)
            template.id = t.id
            context.insert(template)
            for e in t.exercises {
                let entry = TemplateExercise(order: e.order, exercise: nil, notes: e.notes)
                entry.uid = e.uid
                template.exercises.append(entry)
                entry.exercise = e.exercise.flatMap { exercises[$0] }
                for s in e.sets {
                    let set = TemplateSet(order: s.order, weight: s.weight, reps: s.reps, seconds: s.seconds, restSeconds: s.restSeconds)
                    set.uid = s.uid
                    set.typeRaw = s.type
                    entry.sets.append(set)
                }
            }
        }
    }

    private static func restoreWorkout(_ w: BackupPayload.WorkoutItem, exercises: [String: Exercise], context: ModelContext) {
        let workout = Workout(name: w.name, startedAt: w.startedAt, endedAt: w.endedAt, notes: w.notes, templateID: w.templateID)
        workout.id = w.id
        workout.pausedAt = w.pausedAt
        workout.pausedSeconds = w.pausedSeconds
        workout.pauseSpans = w.pauseSpans
        workout.resumedAt = w.resumedAt
        context.insert(workout)
        for e in w.exercises {
            let entry = WorkoutExercise(order: e.order, exercise: nil, notes: e.notes)
            entry.templateExerciseID = e.templateExerciseID
            workout.entries.append(entry)
            entry.exercise = e.exercise.flatMap { exercises[$0] }
            for s in e.sets {
                let set = SetEntry(order: s.order, weight: s.weight, reps: s.reps, distance: s.distance, seconds: s.seconds,
                                   rpe: s.rpe, completedAt: s.completedAt, restSeconds: s.restSeconds, restTakenSeconds: s.restTakenSeconds)
                set.id = s.id
                set.typeRaw = s.type
                set.isWeightPR = s.isWeightPR
                set.isOneRMPR = s.isOneRMPR
                set.isVolumePR = s.isVolumePR
                set.isRepPR = s.isRepPR
                set.templateSetID = s.templateSetID
                entry.sets.append(set)
            }
        }
    }
}
