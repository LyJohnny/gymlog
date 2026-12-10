import AppIntents
import Foundation

// In both targets: the widget extension needs the types for its buttons, the system runs `perform()` in the app.

struct SkipRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skip Rest"
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await LockScreenActions.skipRest()
        return .result()
    }
}

struct CompleteSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Complete Set"
    static let isDiscoverable = false

    /// `SetEntry.id`; completing an already-completed set does nothing.
    @Parameter(title: "Set") var setID: String

    init() {}
    init(setID: UUID) { self.setID = setID.uuidString }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: setID) { await LockScreenActions.completeSet(id: id) }
        return .result()
    }
}
