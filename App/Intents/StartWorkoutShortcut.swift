import AppIntents
import GymCore
import SwiftData

/// "Start Workout" for Shortcuts, Siri and the Action button. Without a template it opens the Start tab: arriving at the
/// gym is not starting. (Not Apple's `StartWorkoutIntent`: that one registers a workout app for the watch's Action button.)
struct OpenStartIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Workout"
    static let description = IntentDescription("Opens GymLog ready to start. Pick a template to start it right away.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Template", description: "Leave empty to choose in the app.")
    var template: TemplateEntity?

    static var parameterSummary: some ParameterSummary { Summary("Start workout \(\.$template)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        // A store that did not open, or is being replaced, shows its own screen.
        guard case let .ready(_, session) = AppBoot.shared.state, !SharedStoreAccess.isReplacing else { return .result() }
        let known = TemplateOrder.asOnStart(in: session.context).map(\.id)
        switch StartIntentPlan.decide(hasActiveWorkout: session.activeWorkout != nil, template: template?.id, known: known) {
        case .openWorkout: session.isExpanded = true
        case .openStart: NotificationCenter.default.post(name: .gymlogOpenStart, object: nil)
        case let .start(id): session.start(templateID: id)
        }
        return .result()
    }
}

extension Notification.Name {
    /// Show the Start tab (`RootView`).
    static let gymlogOpenStart = Notification.Name("gymlogOpenStart")
}

struct TemplateEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Template"
    static let defaultQuery = TemplateQuery()

    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct TemplateQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TemplateEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [TemplateEntity] {
        guard case let .ready(_, session) = AppBoot.shared.state, !SharedStoreAccess.isReplacing else { return [] }
        return TemplateOrder.asOnStart(in: session.context).map { TemplateEntity(id: $0.id, name: $0.name) }
    }
}

struct GymLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenStartIntent(), phrases: ["Start a workout in \(.applicationName)"],
                    shortTitle: "Start Workout", systemImageName: "dumbbell.fill")
    }
}
