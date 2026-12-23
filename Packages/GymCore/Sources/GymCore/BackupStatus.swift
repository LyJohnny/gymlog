import Foundation

extension Notification.Name {
    /// Posted on the main thread when a workout was finished (any path: sheet, Start's paused list, watch).
    public static let gymlogWorkoutFinished = Notification.Name("gymlogWorkoutFinished")
}

/// What the app remembers about its backups between launches (one JSON value in the app's own defaults, so a
/// reinstall starts clean with a new `installID`).
public struct BackupStatus: Codable, Equatable, Sendable {
    public struct Success: Codable, Equatable, Sendable {
        public var date: Date
        public var bytes: Int
        public var workouts: Int
        public var inCloud: Bool
        public var fileName: String

        public init(date: Date, bytes: Int, workouts: Int, inCloud: Bool, fileName: String) {
            self.date = date
            self.bytes = bytes
            self.workouts = workouts
            self.inCloud = inCloud
            self.fileName = fileName
        }
    }

    public struct Failure: Codable, Equatable, Sendable {
        public var date: Date
        public var message: String
        /// iCloud refused it, but a copy was saved on this phone.
        public var savedOnPhone: Bool
    }

    static let key = "backupStatus"

    public private(set) var installID = String(UUID().uuidString.prefix(8)).lowercased()
    private var lastSequence = 0
    public private(set) var lastSuccess: Success?
    /// The latest failure, cleared by the next success or by closing the note in Settings.
    public private(set) var failure: Failure?
    private var lastBannerAt: Date?
    /// Something changed that no finished backup has yet (survives the app being killed mid-backup).
    public private(set) var isDue = false

    public init() {}

    public static func load(_ defaults: UserDefaults) -> BackupStatus {
        if let data = defaults.data(forKey: key), let status = try? JSONDecoder().decode(Self.self, from: data) { return status }
        let new = BackupStatus()
        new.save(defaults) // keep the install id from the first moment
        return new
    }

    public func save(_ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    public mutating func markDue() { isDue = true }

    /// The number for the next backup. Never handed out twice (a failed backup leaves a gap).
    public mutating func takeSequence() -> Int {
        lastSequence += 1
        return lastSequence
    }

    public mutating func succeeded(_ success: Success) {
        lastSuccess = success
        failure = nil
        isDue = false
    }

    /// Returns whether to show the banner: at most once per calendar day. Stays due, so the next launch or workout
    /// tries again.
    public mutating func failed(_ message: String, savedOnPhone: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        failure = Failure(date: now, message: message, savedOnPhone: savedOnPhone)
        isDue = true
        if let lastBannerAt, calendar.isDate(lastBannerAt, inSameDayAs: now) { return false }
        lastBannerAt = now
        return true
    }

    public mutating func dismissFailure() { failure = nil }

    /// Back up at launch: something is still due, nothing was ever backed up, or the last one only reached this phone
    /// and iCloud works again.
    public func needsBackupAtLaunch(cloudAvailable: Bool) -> Bool {
        guard let lastSuccess else { return true }
        return isDue || (cloudAvailable && !lastSuccess.inCloud)
    }
}

/// When a change outside a finished workout (history, templates, measurements, photos) gets its backup: one armed run at a
/// time, `settle` after the change so a burst of edits is one backup, and never within `interval` of the previous
/// backup, whatever that one was for. Leaving the app runs a waiting one at once. A run that fails is not armed again by
/// itself (the next change, workout or launch tries again), so nothing loops.
public struct ChangeBackupThrottle: Sendable {
    public static let interval: TimeInterval = 600
    public static let settle: TimeInterval = 20

    private var lastStart: Date?
    public private(set) var isPending = false

    public init() {}

    /// Returns when to run, nil when a run is already armed (it covers this change too).
    public mutating func changed(now: Date = Date()) -> Date? {
        guard !isPending else { return nil }
        isPending = true
        let soonest = now.addingTimeInterval(Self.settle)
        // A last start in the future: the clock was changed; don't wait for it.
        guard let lastStart, lastStart <= now else { return soonest }
        return max(soonest, lastStart.addingTimeInterval(Self.interval))
    }

    /// Any backup started: it covers everything saved so far.
    public mutating func started(now: Date = Date()) {
        lastStart = now
        isPending = false
    }
}

/// Runs one job at a time. A request while one is running makes it run once more afterwards, however many requests
/// came in, so the last change is always covered and nothing piles up.
public actor BackupRunner {
    private let work: @Sendable () async -> Void
    private var running = false
    private var again = false

    public init(work: @escaping @Sendable () async -> Void) { self.work = work }

    /// Returns when no run is left that covers this request (for a request that joined a running job: at once).
    public func request() async {
        guard !running else { again = true; return }
        running = true
        repeat {
            again = false
            await work()
        } while again
        running = false
    }
}
