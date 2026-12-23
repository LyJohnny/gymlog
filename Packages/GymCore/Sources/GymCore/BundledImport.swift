import Foundation
import SwiftData

/// First-launch import of the bundled Strong CSV. The done flag is set only after the import and its PR pass have
/// finished. While it is missing, every launch runs the (idempotent) import again, however many workouts exist, so an
/// import killed halfway is completed on the next launch. Once set, "Delete all data" does not bring the file back.
public enum BundledImport {
    public static let doneKey = "bundledImportDone"

    static let startedKey = "bundledImportStarted"

    public static func isDone(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: doneKey) }
    /// The first launch was settled another way (a backup restored, or "Continue Without Importing").
    public static func markDone(_ defaults: UserDefaults) { defaults.set(true, forKey: doneKey) }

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
                                   timeZone: TimeZone = .current) throws -> ImportSummary? {
        guard !isDone(defaults) else { return nil }
        let summary = try StrongCSVImporter.run(text, context: context, timeZone: timeZone)
        defaults.set(true, forKey: doneKey)
        return summary
    }

    /// Background-context version for the app.
    public static func runIfNeeded(_ text: String, container: ModelContainer, defaults: UserDefaults,
                                   timeZone: TimeZone = .current,
                                   progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> ImportSummary? {
        guard !isDone(defaults) else { return nil }
        let summary = try await StrongCSVImporter.importCSV(text, into: container, timeZone: timeZone, progress: progress)
        defaults.set(true, forKey: doneKey)
        return summary
    }
}
