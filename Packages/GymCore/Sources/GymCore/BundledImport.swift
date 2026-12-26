import CryptoKit
import Foundation
import SwiftData

/// First-launch import of the bundled Strong CSV. The done flag is set only after the import and its PR pass have
/// finished. While it is missing, every launch runs the (idempotent) import again, however many workouts exist, so an
/// import killed halfway is completed on the next launch. Once set, "Delete all data" does not bring the file back.
///
/// A later build can bring a longer file (Strong only appends). `newWorkouts` and `addNew` then add the workouts after
/// the newest one of the file imported before, once, and only to a store that still has workouts from that file.
public enum BundledImport {
    public static let doneKey = "bundledImportDone"

    static let startedKey = "bundledImportStarted"

    /// The bundled file is written in this zone, wherever the phone is now.
    public static let fileTimeZone = TimeZone(identifier: "America/New_York")!

    /// SHA-256 of the last bundled file that was imported, and the `Date` text of its newest row.
    static let fileKey = "bundledImportFile", newestKey = "bundledImportNewest"
    /// SHA-256 of the last bundled file that had nothing to do with what is in the store.
    static let foreignKey = "bundledImportForeign"
    /// Builds before these keys existed all had the same file; this is its newest row.
    static let firstFileNewest = "2026-12-09 19:43:47"

    static func fingerprint(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func markImported(_ text: String, newest: String, _ defaults: UserDefaults) {
        defaults.set(newest, forKey: newestKey)
        defaults.set(fingerprint(text), forKey: fileKey)
    }

    /// Nothing about the bundled file is remembered (tests that start over).
    public static func forget(_ defaults: UserDefaults) {
        for key in [doneKey, startedKey] { defaults.removeObject(forKey: key) }
        checkFileAgain(defaults)
    }

    /// Call before a backup replaces the store: it may hold an earlier history, so the next launch looks again.
    public static func checkFileAgain(_ defaults: UserDefaults) {
        for key in [fileKey, newestKey, foreignKey] { defaults.removeObject(forKey: key) }
    }

    private static func isPending(_ text: String, _ defaults: UserDefaults) -> Bool {
        guard isDone(defaults) else { return false }
        let file = fingerprint(text)
        return defaults.string(forKey: fileKey) != file && defaults.string(forKey: foreignKey) != file
    }

    /// How many workouts of a changed bundled file are not in the store yet. 0 when it is the file imported last, when
    /// it brings nothing new, or when nothing from the earlier file is in the store ("Delete all data", or "Continue
    /// Without Importing"): what he removed never comes back by itself. Call off the main thread.
    public static func newWorkouts(_ text: String, container: ModelContainer, defaults: UserDefaults) throws -> Int {
        guard isPending(text, defaults) else { return 0 }
        do {
            guard try ModelContext(container).fetchCount(FetchDescriptor<Workout>()) > 0 else { throw StrongCSVImporter.Update.HistoryGone() }
            let summary = try BackupExport.withCopy(of: container) {
                try StrongCSVImporter.run(text, context: $0, timeZone: fileTimeZone, update: pendingUpdate(defaults, dryRun: true))
            }
            if summary.workouts == 0 { markImported(text, newest: summary.newestDate, defaults) }
            return summary.workouts
        } catch is StrongCSVImporter.Update.HistoryGone {
            defaults.set(fingerprint(text), forKey: foreignKey)
            return 0
        }
    }

    /// Adds them, in one save together with their PR flags, never over an edit made meanwhile (`addSafely`). The file is
    /// noted as imported only after that, so a kill at any point leaves either nothing or everything, and running it
    /// again adds nothing. Nil when there was nothing to do.
    public static func addNew(_ text: String, container: ModelContainer, defaults: UserDefaults) async throws -> ImportSummary? {
        guard isPending(text, defaults) else { return nil }
        do {
            let update = pendingUpdate(defaults)
            guard let summary = try await StrongCSVImporter.oneAtATime({
                try await StrongCSVImporter.addSafely(text, into: container, timeZone: fileTimeZone, update: update)
            }) else { return nil }
            markImported(text, newest: summary.newestDate, defaults)
            return summary
        } catch is StrongCSVImporter.Update.HistoryGone {
            defaults.set(fingerprint(text), forKey: foreignKey)
            return nil
        }
    }

    private static func pendingUpdate(_ defaults: UserDefaults, dryRun: Bool = false) -> StrongCSVImporter.Update {
        .init(after: defaults.string(forKey: newestKey) ?? firstFileNewest, dryRun: dryRun)
    }

    public static func isDone(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: doneKey) }
    /// The first launch was settled another way (a backup restored, or "Continue Without Importing").
    public static func markDone(_ defaults: UserDefaults) { defaults.set(true, forKey: doneKey) }

    /// Whether the first launch still has a question to ask. A store that already has workouts was set up (a restore
    /// that was saved, then the app was killed before `markDone`): that is remembered here, and the bundled file is
    /// never offered on top of it, where it could bring back workouts he deleted. An import that was started is not
    /// a question: it is completed.
    public static func needsChoice(_ defaults: UserDefaults, context: ModelContext) -> Bool {
        guard !isDone(defaults), !isStarted(defaults) else { return false }
        guard ((try? context.fetchCount(FetchDescriptor<Workout>())) ?? 0) > 0 else { return true }
        markDone(defaults)
        return false
    }

    /// The import was chosen but has not finished: the next launch completes it without asking again.
    public static func isStarted(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: startedKey) }
    public static func markStarted(_ defaults: UserDefaults) { defaults.set(true, forKey: startedKey) }

    public enum FileError: LocalizedError, Equatable {
        case missing, unreadable
        public var errorDescription: String? {
            switch self {
            case .missing: "The workout history file is missing from this build, so nothing was imported."
            case .unreadable: "The workout history file in this build could not be read, so nothing was imported."
            }
        }
    }

    /// The bundled CSV's text; `missing` for a nil URL (left out of the build), `unreadable` when it can't be read.
    public static func bundledText(at url: URL?) throws -> String {
        guard let url else { throw FileError.missing }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw FileError.unreadable }
        return text
    }

    /// Returns nil when the import already finished on an earlier launch.
    public static func runIfNeeded(_ text: String, context: ModelContext, defaults: UserDefaults,
                                   timeZone: TimeZone = fileTimeZone) throws -> ImportSummary? {
        guard !isDone(defaults) else { return nil }
        let summary = try StrongCSVImporter.run(text, context: context, timeZone: timeZone)
        markImported(text, newest: summary.newestDate, defaults)
        defaults.set(true, forKey: doneKey)
        return summary
    }

    /// Background-context version for the app.
    public static func runIfNeeded(_ text: String, container: ModelContainer, defaults: UserDefaults,
                                   timeZone: TimeZone = fileTimeZone,
                                   progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary? {
        guard !isDone(defaults) else { return nil }
        let summary = try await StrongCSVImporter.importCSV(text, into: container, timeZone: timeZone, progress: progress)
        markImported(text, newest: summary.newestDate, defaults)
        defaults.set(true, forKey: doneKey)
        return summary
    }
}
