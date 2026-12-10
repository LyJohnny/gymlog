import Foundation

/// Body-part sections for the Start template grid and the Exercises list.
///
/// - Fixed order: Legs, Chest, Back, Shoulders, Arms, Core, Full Body, Cardio, Other. Groups with nothing in them are
///   dropped.
/// - A template's group is the body part of its FIRST exercise (a template with no exercises goes to Other). A mixed
///   template ("Chest Press, Leg Press") is listed once, under its first exercise's group.
/// - Items keep their input order inside a group (Start passes them most-recent first).
public enum BodyPartGrouping {
    public static let order: [BodyPart] = [.legs, .chest, .back, .shoulders, .arms, .core, .fullBody, .cardio, .other]

    public struct Group<Item> {
        public let bodyPart: BodyPart
        public let items: [Item]
    }

    /// Splits `items` into body-part groups in `order`, keeping input order inside each group.
    public static func group<Item>(_ items: [Item], by bodyPart: (Item) -> BodyPart) -> [Group<Item>] {
        var buckets: [BodyPart: [Item]] = [:]
        for item in items { buckets[bodyPart(item), default: []].append(item) }
        return order.compactMap { part in buckets[part].map { Group(bodyPart: part, items: $0) } }
    }

    /// Templates grouped by their first exercise's body part (`nil` = no exercises -> Other).
    public static func templates<T>(_ templates: [T], firstExerciseBodyPart: (T) -> BodyPart?) -> [Group<T>] {
        group(templates) { firstExerciseBodyPart($0) ?? .other }
    }

    /// Used exercises first (most uses first, ties A-Z), then the never-used ones A-Z.
    public static func usedFirst<E>(_ items: [E], name: (E) -> String, uses: (E) -> Int) -> [E] {
        items.sorted { a, b in
            let (ua, ub) = (uses(a), uses(b))
            if ua != ub { return ua > ub }
            return name(a).localizedCaseInsensitiveCompare(name(b)) == .orderedAscending
        }
    }

    /// Exercises tab in "By body part" mode and the add-exercise picker. Searching gives ONE flat section
    /// (`bodyPart == nil`, no header) with the matches used-first; otherwise one section per body part, each used-first
    /// then A-Z. `alsoMatchBodyPart`: a search for "legs" also finds every Legs exercise (the picker).
    public static func exerciseSections<E>(_ items: [E], search: String, name: (E) -> String,
                                           bodyPart: (E) -> BodyPart, uses: (E) -> Int,
                                           alsoMatchBodyPart: Bool = false) -> [(bodyPart: BodyPart?, items: [E])] {
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let hits = items.filter {
                name($0).localizedStandardContains(q) || (alsoMatchBodyPart && bodyPart($0).displayName.localizedStandardContains(q))
            }
            let matches = usedFirst(hits, name: name, uses: uses)
            return matches.isEmpty ? [] : [(nil, matches)]
        }
        return group(usedFirst(items, name: name, uses: uses), by: bodyPart).map { ($0.bodyPart, $0.items) }
    }
}
