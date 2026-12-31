import CryptoKit
import Foundation

/// A full backup as one file: everything the app stores, as JSON that goes through the model layer (not a copy of the
/// SQLite file), so it can be restored into a later version of the store.
///
///     GYMLOG-BACKUP\n
///     {manifest: one line of plain JSON}\n
///     <the payload: JSON compressed with raw deflate>
///
/// The first two lines are readable in any text editor. The payload can be read without the app:
/// `python3 -c "import sys,zlib;d=open(sys.argv[1],'rb').read().split(b'\n',2)[2];print(zlib.decompress(d,-15).decode())" FILE`
public enum BackupFormat {
    /// Raise it whenever a field is added to `BackupPayload`: an older app then refuses the file instead of silently
    /// dropping what it doesn't know. New fields must be optional so older files still decode.
    public static let version = 1
    static let magic = Data("GYMLOG-BACKUP\n".utf8)
}

public enum BackupError: LocalizedError, Equatable {
    case notABackup
    case damaged
    case newerVersion(Int)
    case timedOut
    case verificationFailed

    public var errorDescription: String? {
        switch self {
        case .notABackup: "This file is not a GymLog backup."
        case .damaged: "This backup is damaged and can't be restored. Try an older one."
        case .newerVersion: "This backup was made by a newer version of GymLog. Update the app, then restore it."
        case .timedOut: "iCloud didn't answer in time. Check your connection and try again."
        case .verificationFailed: "The backup could not be read back after writing it."
        }
    }
}

public struct BackupCounts: Codable, Equatable, Sendable {
    /// Finished workouts.
    public var workouts = 0
    /// In progress or paused.
    public var unfinishedWorkouts = 0
    public var sets = 0
    public var exercises = 0
    public var templates = 0
    public var measurements = 0
    public var photos = 0
    public init() {}
}

/// Why a backup was made. The two "before" kinds are pinned: see `BackupRetention`.
public enum BackupKind: String, Codable, Equatable, Hashable, Sendable {
    case regular, beforeDelete = "before-delete", beforeRestore = "before-restore", beforeImport = "before-import"
    public var isPinned: Bool { self != .regular }
}

/// Who made the backup and when (the rest of the manifest is filled in by `BackupFile.encode`).
public struct BackupOrigin: Equatable, Sendable {
    public var createdAt: Date
    public var appBuild: String
    public var deviceName: String
    /// Random id of this installation; pruning only ever deletes backups with the same id.
    public var installID: String
    /// Counts up with every backup of this installation: the order of backups even when the clock was wrong.
    public var sequence: Int
    public var kind: BackupKind

    public init(createdAt: Date = Date(), appBuild: String, deviceName: String, installID: String, sequence: Int,
                kind: BackupKind = .regular) {
        self.createdAt = createdAt
        self.appBuild = appBuild
        self.deviceName = deviceName
        self.installID = installID
        self.sequence = sequence
        self.kind = kind
    }
}

public struct BackupManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var createdAt: Date
    public var appBuild: String
    public var deviceName: String
    public var installID: String
    public var sequence: Int
    public var kind: BackupKind
    public var counts: BackupCounts
    public var payloadBytes: Int
    public var payloadSHA256: String
}

public enum BackupFile {
    public static func encode(_ payload: BackupPayload, origin: BackupOrigin,
                              formatVersion: Int = BackupFormat.version) throws -> Data {
        let body = try (payload.json() as NSData).compressed(using: .zlib) as Data
        let manifest = BackupManifest(formatVersion: formatVersion, createdAt: origin.createdAt, appBuild: origin.appBuild,
                                      deviceName: origin.deviceName, installID: origin.installID, sequence: origin.sequence, kind: origin.kind, counts: payload.counts,
                                      payloadBytes: body.count, payloadSHA256: sha256(body))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes] // one line: JSON escapes newlines in strings
        encoder.dateEncodingStrategy = .iso8601
        return try BackupFormat.magic + encoder.encode(manifest) + Data("\n".utf8) + body
    }

    /// The manifest from the start of a file (the payload does not have to be there). Refuses newer formats.
    public static func manifest(in data: Data) throws -> BackupManifest { try split(data).manifest }

    /// Checks everything (version, length, checksum, counts) before anything is handed out.
    public static func decode(_ data: Data) throws -> (manifest: BackupManifest, payload: BackupPayload) {
        let (manifest, body) = try split(data)
        guard body.count == manifest.payloadBytes, sha256(body) == manifest.payloadSHA256,
              let json = try? (body as NSData).decompressed(using: .zlib) as Data,
              let payload = try? BackupPayload(json: json), payload.counts == manifest.counts else { throw BackupError.damaged }
        return (manifest, payload)
    }

    private static func split(_ data: Data) throws -> (manifest: BackupManifest, body: Data) {
        guard data.starts(with: BackupFormat.magic) else { throw BackupError.notABackup }
        let rest = data.dropFirst(BackupFormat.magic.count)
        guard let end = rest.firstIndex(of: UInt8(ascii: "\n")) else { throw BackupError.damaged }
        let line = Data(rest[rest.startIndex..<end])
        // The version is read on its own first: a newer manifest may not decode as ours.
        struct Version: Decodable { var formatVersion: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: line).formatVersion else { throw BackupError.damaged }
        guard version <= BackupFormat.version else { throw BackupError.newerVersion(version) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(BackupManifest.self, from: line) else { throw BackupError.damaged }
        return (manifest, Data(rest[rest.index(after: end)...]))
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Everything in the store, the settings and the photos. Plain values mirroring `Models.swift` field by field; enums
/// stay raw strings so a value this build doesn't know survives a round trip. Exercises are referenced by their
/// (unique) name.
public struct BackupPayload: Codable, Sendable {
    public struct ExerciseItem: Codable, Sendable {
        public var id: UUID
        public var name: String
        public var category: String
        public var bodyPart: String
        public var notes: String
        public var isCustom: Bool
        public var weightIncrement: Double?
        public var defaultRestSeconds: Int?
        public var photoFileName: String?
        public var pinnedNote: String?
        public var libraryKey: String?
        public var videoURL: String?
    }

    public struct TemplateItem: Codable, Sendable {
        public var id: UUID
        public var name: String
        public var folderName: String?
        public var notes: String
        public var sortOrder: Int
        public var createdAt: Date
        public var lastPerformedAt: Date?
        public var exercises: [TemplateExerciseItem]
    }

    public struct TemplateExerciseItem: Codable, Sendable {
        public var uid: UUID?
        public var order: Int
        public var exercise: String?
        public var notes: String
        public var sets: [TemplateSetItem]
    }

    public struct TemplateSetItem: Codable, Sendable {
        public var uid: UUID?
        public var order: Int
        public var type: String
        public var weight: Double?
        public var reps: Int?
        public var seconds: Double?
        public var restSeconds: Int
    }

    public struct WorkoutItem: Codable, Sendable {
        public var id: UUID
        public var name: String
        public var startedAt: Date
        public var endedAt: Date?
        public var notes: String
        public var templateID: UUID?
        public var pausedAt: Date?
        public var pausedSeconds: Double?
        public var pauseSpans: [Date]?
        public var resumedAt: Date?
        /// nil in backups made before zones were recorded.
        public var timeZoneID: String?
        public var exercises: [WorkoutExerciseItem]
    }

    public struct WorkoutExerciseItem: Codable, Sendable {
        public var order: Int
        public var exercise: String?
        public var notes: String
        public var templateExerciseID: UUID?
        public var sets: [SetItem]
    }

    public struct SetItem: Codable, Sendable {
        public var id: UUID
        public var order: Int
        public var type: String
        public var weight: Double?
        public var reps: Int?
        public var distance: Double?
        public var seconds: Double?
        public var rpe: Double?
        public var completedAt: Date?
        public var restSeconds: Int
        public var restTakenSeconds: Int?
        public var isWeightPR: Bool
        public var isOneRMPR: Bool
        public var isVolumePR: Bool
        public var isRepPR: Bool
        public var templateSetID: UUID?
    }

    public struct MeasurementItem: Codable, Sendable {
        public var kind: String
        public var value: Double
        public var date: Date
    }

    public var exercises: [ExerciseItem] = []
    public var templates: [TemplateItem] = []
    public var workouts: [WorkoutItem] = []
    public var measurements: [MeasurementItem] = []
    public var settings: [String: BackupSettings.Value] = [:]
    /// Exercise photos (JPEG) by file name.
    public var photos: [String: Data] = [:]

    public init() {}

    public var counts: BackupCounts {
        var c = BackupCounts()
        c.workouts = workouts.count { $0.endedAt != nil }
        c.unfinishedWorkouts = workouts.count - c.workouts
        c.sets = workouts.reduce(0) { $0 + $1.exercises.reduce(0) { $0 + $1.sets.count } }
        c.exercises = exercises.count
        c.templates = templates.count
        c.measurements = measurements.count
        c.photos = photos.count
        return c
    }

    /// Same content, same bytes (sorted keys). Dates and numbers are written exactly (no rounding to seconds).
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(self)
    }

    public init(json: Data) throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        self = try decoder.decode(Self.self, from: json)
    }
}

/// The settings that belong to him rather than to this install. Left out on purpose: the running rest timer, the
/// planned end time, the watch command log and the first-import flag.
public enum BackupSettings {
    public enum Value: Codable, Equatable, Sendable {
        case bool(Bool), int(Int), string(String)
    }

    enum Kind { case bool, int, string }

    /// In the App Group defaults.
    static let shared: [String: Kind] = [
        AppSettings.Key.defaultRest: .int, AppSettings.Key.oneTapStart: .bool, AppSettings.Key.alwaysUpdateTemplate: .bool,
        AppSettings.Key.weeklyGoal: .int, AppSettings.Key.sound: .bool, AppSettings.Key.haptics: .bool,
        ExerciseVideo.channelKey: .string,
    ]
    /// How lists are shown, in the app's own defaults (keys: StartView, ExercisesView, HistoryView, SetTable,
    /// WorkoutMuscleStrip).
    static let app: [String: Kind] = [
        "templateSortV2": .string, "templateGrouping": .string, "templateCollapsedGroups": .string,
        "exerciseListMode": .string, "historyMode": .string, "focusMetric": .string, "workoutMusclesCollapsed": .bool,
    ]

    static func read(shared: UserDefaults, app: UserDefaults) -> [String: Value] {
        var out: [String: Value] = [:]
        for (defaults, keys) in [(shared, Self.shared), (app, Self.app)] {
            for (key, kind) in keys where defaults.object(forKey: key) != nil {
                switch kind {
                case .bool: out[key] = .bool(defaults.bool(forKey: key))
                case .int: out[key] = .int(defaults.integer(forKey: key))
                case .string: out[key] = defaults.string(forKey: key).map { .string($0) }
                }
            }
        }
        return out
    }

    /// Known keys only, each with its own type; a key the backup doesn't have goes back to its default.
    static func write(_ values: [String: Value], shared: UserDefaults, app: UserDefaults) {
        for (defaults, keys) in [(shared, Self.shared), (app, Self.app)] {
            for (key, kind) in keys {
                switch (kind, values[key]) {
                case (.bool, .bool(let v)): defaults.set(v, forKey: key)
                case (.int, .int(let v)): defaults.set(v, forKey: key)
                case (.string, .string(let v)): defaults.set(v, forKey: key)
                default: defaults.removeObject(forKey: key)
                }
            }
        }
    }
}
