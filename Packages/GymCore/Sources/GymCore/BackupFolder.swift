import Foundation

/// What a backup's file name says, so a list needs no downloads:
/// `GymLog 2026-12-22 14.30.05-0500 1351 workouts a1b2c3d4.gymlogbackup`
public struct BackupName: Equatable, Hashable, Sendable {
    public static let fileExtension = "gymlogbackup"

    /// To the second.
    public let createdAt: Date
    public let workouts: Int
    public let installID: String

    public init(createdAt: Date, workouts: Int, installID: String) {
        self.createdAt = Date(timeIntervalSince1970: createdAt.timeIntervalSince1970.rounded(.down))
        self.workouts = workouts
        self.installID = installID
    }

    public var fileName: String {
        "GymLog \(Self.formatter().string(from: createdAt)) \(workouts) workouts \(installID).\(Self.fileExtension)"
    }

    /// Nil for anything this app did not name itself (such files are never listed or pruned).
    public init?(fileName: String) {
        let parts = fileName.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 6, parts[0] == "GymLog", parts[4] == "workouts",
              let date = Self.formatter().date(from: "\(parts[1]) \(parts[2])"), let workouts = Int(parts[3]), workouts >= 0,
              parts[5].hasSuffix(".\(Self.fileExtension)") else { return nil }
        self.init(createdAt: date, workouts: workouts, installID: String(parts[5].dropLast(Self.fileExtension.count + 1)))
    }

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH.mm.ssZ"
        return f
    }
}

public struct BackupEntry: Equatable, Hashable, Identifiable, Sendable {
    public let url: URL
    public let name: BackupName
    public var id: URL { url }
    public init?(url: URL) {
        guard let name = BackupName(fileName: url.lastPathComponent) else { return nil }
        self.url = url
        self.name = name
    }
}

/// Writing, listing, reading and pruning backups in one folder (the iCloud container's Documents, or a local folder).
/// All blocking: call off the main thread. Every access is coordinated, and gives up after `timeout` so a stuck iCloud
/// can never hang a backup.
public struct BackupFolder: Sendable {
    public let url: URL
    public var timeout: TimeInterval

    public init(_ url: URL, timeout: TimeInterval = 60) {
        self.url = url
        self.timeout = timeout
    }

    /// Newest first.
    public func entries() -> [BackupEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return Self.sorted(files.compactMap(BackupEntry.init(url:)))
    }

    public static func sorted(_ entries: [BackupEntry]) -> [BackupEntry] {
        entries.sorted { ($0.name.createdAt, $0.url.path) > ($1.name.createdAt, $1.url.path) }
    }

    /// The backup to offer first: the newest one with workouts in it (after "Delete all data" the newest is empty).
    public static func best(_ entries: [BackupEntry]) -> BackupEntry? {
        let s = sorted(entries)
        return s.first { $0.name.workouts > 0 } ?? s.first
    }

    /// Writes one new backup and prunes old ones. The data goes to a temporary file, is read back and checked, and
    /// only then moved into the folder: an interrupted or failed backup leaves nothing there and touches no other file.
    @discardableResult
    public func write(_ data: Data, name: BackupName, keep: Int = BackupRetention.newest) throws -> BackupEntry {
        try write(data, name: name, keep: keep, beforeMove: nil)
    }

    /// `beforeMove` (tests only) stands in for a crash or an error between writing and moving.
    func write(_ data: Data, name: BackupName, keep: Int, beforeMove: ((URL) throws -> Void)?) throws -> BackupEntry {
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        let temp = fm.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).partial")
        defer { try? fm.removeItem(at: temp) }
        try data.write(to: temp)
        try beforeMove?(temp)
        guard let back = try? Data(contentsOf: temp), (try? BackupFile.decode(back)) != nil else { throw BackupError.verificationFailed }
        let target = url.appending(path: name.fileName)
        try coordinate(writing: target, options: .forReplacing) { actual in
            if fm.fileExists(atPath: actual.path) {
                _ = try fm.replaceItemAt(actual, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: actual)
            }
        }
        for old in BackupRetention.toDelete(entries(), justWritten: name, keep: keep) {
            try? coordinate(writing: old.url, options: .forDeleting) { try fm.removeItem(at: $0) }
        }
        guard let entry = BackupEntry(url: target) else { throw BackupError.verificationFailed }
        return entry
    }

    /// The whole file, downloaded from iCloud first when needed.
    public func read(_ entry: BackupEntry) throws -> Data {
        try? FileManager.default.startDownloadingUbiquitousItem(at: entry.url) // throws for files outside iCloud
        var data: Data?
        try coordinate(reading: entry.url) { data = try Data(contentsOf: $0) }
        guard let data else { throw BackupError.timedOut }
        return data
    }

    /// Only the first lines are read, but iCloud still downloads the whole file.
    public func manifest(_ entry: BackupEntry) throws -> BackupManifest {
        var head = Data()
        try coordinate(reading: entry.url) {
            let handle = try FileHandle(forReadingFrom: $0)
            defer { try? handle.close() }
            head = try handle.read(upToCount: 64 * 1024) ?? Data()
        }
        return try BackupFile.manifest(in: head)
    }

    // MARK: Coordination

    private func coordinate(writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        try coordinate(body) { $0.coordinate(writingItemAt: url, options: options, error: $1, byAccessor: $2) }
    }

    private func coordinate(reading url: URL, _ body: (URL) throws -> Void) throws {
        try coordinate(body) { $0.coordinate(readingItemAt: url, options: [], error: $1, byAccessor: $2) }
    }

    private func coordinate(_ body: (URL) throws -> Void,
                            with start: @escaping (NSFileCoordinator, NSErrorPointer, (URL) -> Void) -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        let watchdog = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer { watchdog.cancel() }
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        start(coordinator, &coordinationError) { actual in result = Result { try body(actual) } }
        if let coordinationError {
            throw coordinationError.code == NSUserCancelledError ? BackupError.timedOut : coordinationError
        }
        guard let result else { throw BackupError.timedOut }
        try result.get()
    }
}

/// Which backups stay: the newest 5, the newest of each month going back 6 months, and always the newest one that has
/// workouts in it. Only backups of the same installation are ever deleted, so a fresh install that starts over can
/// never push out the backups of the old phone.
public enum BackupRetention {
    public static let newest = 5
    static let months = 6

    public static func toDelete(_ entries: [BackupEntry], justWritten: BackupName, keep: Int = newest,
                                calendar: Calendar = .current) -> [BackupEntry] {
        let mine = BackupFolder.sorted(entries.filter { $0.name.installID == justWritten.installID })
        // By name: listed URLs can spell the same file differently (/var, /private/var).
        var kept = Set(mine.prefix(keep).map(\.name))
        kept.insert(justWritten) // even when the clock was once ahead and older files look newer
        if let withData = mine.first(where: { $0.name.workouts > 0 }) { kept.insert(withData.name) }
        if keep >= newest {
            for back in 0...months {
                guard let day = calendar.date(byAdding: .month, value: -back, to: justWritten.createdAt) else { continue }
                let month = mine.filter { calendar.isDate($0.name.createdAt, equalTo: day, toGranularity: .month) }
                if let pick = BackupFolder.best(month) { kept.insert(pick.name) }
            }
        }
        return mine.filter { !kept.contains($0.name) }
    }
}
