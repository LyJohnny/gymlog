import Foundation
import GymCore
import SwiftData

/// The orders of the Exercises tab, saved under `ExercisesView.modeKey`. The old "usedFirst" is unknown now and falls
/// back to A–Z, which starts with a "Most used" section.
enum ExerciseListMode: String, CaseIterable {
    case az, bodyPart, equipment
    var title: String {
        switch self {
        case .az: "A–Z"
        case .bodyPart: "Body Part"
        case .equipment: "Equipment"
        }
    }
}

/// One list section. `title` nil = no header (search results).
struct ExerciseListSection {
    let id: String
    let title: String?
    let items: [Exercise]
    /// A letter of the A–Z index (not "Most used", not a body part).
    var isLetter = false
}

/// The Exercises list in sections, worked out again only when something it depends on has changed.
final class ExerciseSectionCache {
    private struct Input: Equatable {
        struct Item: Equatable {
            let id: PersistentIdentifier
            let name: String
            let bodyPart: BodyPart
            let category: ExerciseCategory
        }
        let items: [Item]
        let counts: [String: Int]
        let mode: ExerciseListMode
        let search: String
    }

    static let mostUsedLimit = 10
    private var input: Input?
    private var sections: [ExerciseListSection] = []

    func sections(_ exercises: [Exercise], counts: [String: Int], mode: ExerciseListMode, search: String) -> [ExerciseListSection] {
        let new = Input(items: exercises.map { .init(id: $0.persistentModelID, name: $0.name, bodyPart: $0.bodyPart, category: $0.category) },
                        counts: counts, mode: mode, search: search.trimmingCharacters(in: .whitespaces))
        if new != input {
            input = new
            sections = Self.build(exercises, new)
        }
        return sections
    }

    private static func build(_ exercises: [Exercise], _ input: Input) -> [ExerciseListSection] {
        let uses: (Exercise) -> Int = { input.counts[$0.name] ?? 0 }
        // A search is one flat list in every mode, most performed first.
        if !input.search.isEmpty {
            return BodyPartGrouping.exerciseSections(exercises, search: input.search, name: \.name, bodyPart: \.bodyPart, uses: uses)
                .map { ExerciseListSection(id: "results", title: nil, items: $0.items) }
        }
        let usedFirst = BodyPartGrouping.usedFirst(exercises, name: \.name, uses: uses)
        switch input.mode {
        case .az:
            // 137 of the 158 library exercises were never done; his own come first, and again under their letter.
            let most = usedFirst.prefix(mostUsedLimit).filter { uses($0) > 0 }
            let sorted = exercises.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let groups = Dictionary(grouping: sorted) { letter($0.name) }
            // "#" goes last, like Contacts.
            let letters = groups.keys.sorted { ($0 == "#" ? 1 : 0, $0) < ($1 == "#" ? 1 : 0, $1) }
            return (most.isEmpty ? [] : [ExerciseListSection(id: "mostUsed", title: "Most used", items: most)])
                + letters.map { ExerciseListSection(id: $0, title: $0, items: groups[$0]!, isLetter: true) }
        case .bodyPart:
            return BodyPartGrouping.group(usedFirst, by: \.bodyPart)
                .map { ExerciseListSection(id: $0.bodyPart.rawValue, title: $0.bodyPart.displayName, items: $0.items) }
        case .equipment:
            let groups = Dictionary(grouping: usedFirst, by: \.category)
            return ExerciseCategory.allCases.compactMap { c in
                groups[c].map { ExerciseListSection(id: c.rawValue, title: c.displayName, items: $0) }
            }
        }
    }

    /// "É" files under E; digits and symbols under "#".
    static func letter(_ name: String) -> String {
        let first = name.trimmingCharacters(in: .whitespaces).prefix(1)
            .folding(options: .diacriticInsensitive, locale: nil).uppercased()
        return first.count == 1 && ("A"..."Z").contains(first) ? first : "#"
    }
}
