import Foundation
import GymCore
import SwiftData

/// The order of the templates on the Start tab, also sent to the watch. No UI, so it can be tested on the Mac (symlinked
/// into Packages/GymCore/Tests/GymCoreTests).
enum TemplateOrder {
    enum Sort: String, CaseIterable {
        case recent, custom, name, lastPerformed
        var title: String {
            switch self {
            case .recent: "Recent (Done Today Last)"
            case .custom: "Default Order"
            case .name: "Name"
            case .lastPerformed: "Last Performed"
            }
        }
    }

    /// "By Body Part" sections (default) or the flat grid ("One List"; raw value kept so saved choices survive).
    enum Grouping: String, CaseIterable {
        case bodyPart, recent
        var title: String { self == .bodyPart ? "By Body Part" : "One List" }
    }

    static let sortKey = "templateSortV2"
    static let groupingKey = "templateGrouping"

    static func sort(_ templates: [WorkoutTemplate], by sort: Sort, today: [Workout]) -> [WorkoutTemplate] {
        let byRecent = templates.sorted { ($0.lastPerformedAt ?? .distantPast) > ($1.lastPerformedAt ?? .distantPast) }
        switch sort {
        case .recent:
            // Most recently performed first; what he already did today moves to the end (keeps its green check).
            let done = doneToday(today)
            return byRecent.filter { !isDone($0, done) } + byRecent.filter { isDone($0, done) }
        case .custom: return templates.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        case .name: return templates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastPerformed: return byRecent
        }
    }

    /// Body-part sections, keeping the sort order inside each (group = first exercise's body part, `BodyPartGrouping`).
    static func groups(_ sorted: [WorkoutTemplate]) -> [BodyPartGrouping.Group<WorkoutTemplate>] {
        BodyPartGrouping.templates(sorted) { $0.sortedExercises.first?.exercise?.bodyPart }
    }

    /// Ids and names of what was finished today.
    static func doneToday(_ today: [Workout]) -> Set<String> {
        Set(today.flatMap { [$0.templateID?.uuidString, $0.name.lowercased()].compactMap { $0 } })
    }

    static func isDone(_ template: WorkoutTemplate, _ done: Set<String>) -> Bool {
        done.contains(template.id.uuidString) || done.contains(template.name.lowercased())
    }

    /// Every template in one list as the Start tab shows them from top to bottom (collapsed groups included).
    static func asOnStart(in context: ModelContext, defaults: UserDefaults = .standard, now: Date = Date()) -> [WorkoutTemplate] {
        let templates = (try? context.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
        let today = (try? context.fetch(FetchDescriptor<Workout>(
            predicate: WorkoutPause.finished(endedSince: Calendar.current.startOfDay(for: now))))) ?? []
        let sorted = sort(templates, by: Sort(rawValue: defaults.string(forKey: sortKey) ?? "") ?? .recent, today: today)
        let grouping = Grouping(rawValue: defaults.string(forKey: groupingKey) ?? "") ?? .bodyPart
        return grouping == .bodyPart ? groups(sorted).flatMap(\.items) : sorted
    }
}
