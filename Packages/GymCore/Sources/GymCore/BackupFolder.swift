import Foundation

/// What a backup's file name says, so listing and pruning need no downloads:
/// `GymLog 2026-12-22 14.30.05-0500 1351 workouts no42 a1b2c3d4.gymlogbackup`, pinned ones with ` before-delete` or
/// ` before-restore` at the end.
public struct BackupName: Equatable, Hashable, Sendable {
    public static let fileExtension = "gymlogbackup"

    /// What the clock said, to the second. For ordering use `BackupFolder.sorted` (the clock can be wrong).
    public let createdAt: Date
    public let workouts: Int
    public let sequence: Int
    public let installID: String
    public let kind: BackupKind

    public init(createdAt: Date, workouts: Int, sequence: Int, installID: String, kind: BackupKind = .regular) {
        self.createdAt = Date(timeIntervalSince1970: createdAt.timeIntervalSince1970.rounded(.down))
        self.workouts = workouts
        self.sequence = sequence
        self.installID = installID
        self.kind = kind
    }

    public init(origin: BackupOrigin, workouts: Int) {
        self.init(createdAt: origin.createdAt, workouts: workouts, sequence: origin.sequence, installID: origin.installID, kind: origin.kind)
    }

    public var fileName: String {
        "GymLog \(Self.formatter().string(from: createdAt)) \(workouts) workouts no\(sequence) \(installID)"
            + (kind.isPinned ? " \(kind.rawValue)" : "") + ".\(Self.fileExtension)"
    }

    /// Nil for anything this app did not name itself (such files are never listed or pruned).
    public init?(fileName: String) {
        guard fileName.hasSuffix(".\(Self.fileExtension)") else { return nil }
        let parts = fileName.dropLast(Self.fileExtension.count + 1).split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 7 || parts.count == 8, parts[0] == "GymLog", parts[4] == "workouts", parts[5].hasPrefix("no"),
              let date = Self.formatter().date(from: "\(parts[1]) \(parts[2])"), let workouts = Int(parts[3]), workouts >= 0,
              let sequence = Int(parts[5].dropFirst(2)),
              let kind = parts.count == 7 ? .regular : BackupKind(rawValue: parts[7]) else { return nil }
        self.init(createdAt: date, workouts: workouts, sequence: sequence, installID: parts[6], kind: kind)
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
    init(url: URL, name: BackupName) {
        self.url = url
        self.name = name
    }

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

    /// Newest first. Backups of one installation are ordered by their sequence number, never by the clock; the dates
    /// only place different installations against each other, and a date in the future counts as "no later than the
    /// backup after it".
    public static func sorted(_ entries: [BackupEntry], now: Date = Date()) -> [BackupEntry] {
        let dates = saneDates(entries.map(\.name), now: now)
        return entries.sorted {
            (dates[$0.name]!, $0.name.sequence, $0.url.path) > (dates[$1.name]!, $1.name.sequence, $1.url.path)
        }
    }

    /// A believable date per backup: never in the future, never earlier than the installation's previous backup.
    static func saneDates(_ names: [BackupName], now: Date) -> [BackupName: Date] {
        var out: [BackupName: Date] = [:]
        for (_, group) in Dictionary(grouping: Set(names), by: \.installID) {
            let ordered = group.sorted { ($0.sequence, $0.createdAt) < ($1.sequence, $1.createdAt) }
            var next = now
            for name in ordered.reversed() {
                next = name.createdAt <= now ? name.createdAt : next
                out[name] = next
            }
            var previous = Date.distantPast
            for name in ordered {
                previous = max(previous, out[name]!)
                out[name] = previous
            }
        }
        return out
    }

    /// What to offer on first launch: the newest backup with workouts in it (after "Delete all data" the newest is
    /// empty), and the largest one when it holds clearly more (over 20% and at least 5 workouts more).
    public static func offer(_ entries: [BackupEntry], now: Date = Date()) -> (newest: BackupEntry, largest: BackupEntry?)? {
        let s = sorted(entries, now: now)
        guard let newest = s.first(where: { $0.name.workouts > 0 }) ?? s.first, let largest = Self.largest(s) else { return nil }
        let few = newest.name.workouts, many = largest.name.workouts
        return (newest, Double(many) > Double(few) * 1.2 && many >= few + 5 ? largest : nil)
    }

    /// Most workouts, the newest of those (`sorted`: newest first).
    static func largest(_ sorted: [BackupEntry]) -> BackupEntry? {
        sorted.reduce(nil) { best, e in best.map { $0.name.workouts >= e.name.workouts } == true ? best : e }
    }

    /// Writes one new backup and prunes old ones. The data goes to a temporary file, is read back and checked, and
    /// only then moved into the folder: an interrupted or failed backup leaves nothing there and touches no other file.
    @discardableResult
    public func write(_ data: Data, name: BackupName, now: Date = Date()) throws -> BackupEntry {
        try write(data, name: name, now: now, beforeMove: nil)
    }

    /// `beforeMove` (tests only) stands in for a crash or an error between writing and moving.
    func write(_ data: Data, name: BackupName, now: Date = Date(), beforeMove: ((URL) throws -> Void)?) throws -> BackupEntry {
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
        for old in BackupRetention.toDelete(entries(), justWritten: name, now: now) {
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

/// Which backups stay in a folder:
/// 1. the largest one (most workouts), however old: a small history can never push out a big one;
/// 2. the newest 5 regular ones;
/// 3. the largest of each month, this one and the 6 before it;
/// 4. the newest 3 made right before "Delete all data" or a restore, and the newest one made before an app update added
///    workouts (its own slot, so it never pushes out one of those).
/// Only backups of the same installation are ever deleted, so a fresh install that starts over can never push out the
/// backups of the old phone.
public enum BackupRetention {
    static let newest = 5
    static let pinned = 3
    static let months = 6

    public static func toDelete(_ entries: [BackupEntry], justWritten: BackupName, now: Date = Date(),
                                calendar: Calendar = .current) -> [BackupEntry] {
        let mine = BackupFolder.sorted(entries.filter { $0.name.installID == justWritten.installID }, now: now)
        let dates = BackupFolder.saneDates(mine.map(\.name), now: now)
        // By name: listed URLs can spell the same file differently (/var, /private/var).
        var kept: Set<BackupName> = [justWritten]
        if let largest = BackupFolder.largest(mine) { kept.insert(largest.name) }
        kept.formUnion(mine.filter { !$0.name.kind.isPinned }.prefix(newest).map(\.name))
        kept.formUnion(mine.filter { $0.name.kind.isPinned && $0.name.kind != .beforeImport }.prefix(pinned).map(\.name))
        kept.formUnion(mine.filter { $0.name.kind == .beforeImport }.prefix(1).map(\.name))
        for back in 0...months {
            guard let day = calendar.date(byAdding: .month, value: -back, to: now) else { continue }
            let month = mine.filter { calendar.isDate(dates[$0.name]!, equalTo: day, toGranularity: .month) }
            if let largest = BackupFolder.largest(month) { kept.insert(largest.name) }
        }
        return mine.filter { !kept.contains($0.name) }
    }
}
