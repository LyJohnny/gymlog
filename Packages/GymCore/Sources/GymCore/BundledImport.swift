import Foundation
import SwiftData

/// First-launch import of the bundled Strong CSV. The done flag is set only after the import and its PR pass have
/// finished. While it is missing, every launch runs the (idempotent) import again, however many workouts exist, so an
/// import killed halfway is completed on the next launch. Once set, "Delete all data" does not bring the file back.
public enum BundledImport {
    public static let doneKey = "bundledImportDone"

    public static func isDone(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: doneKey) }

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
