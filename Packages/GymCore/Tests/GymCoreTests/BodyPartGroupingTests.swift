import XCTest
@testable import GymCore

final class BodyPartGroupingTests: XCTestCase {
    struct T { let name: String; let parts: [BodyPart] }
    struct E { let name: String; let part: BodyPart; let uses: Int }

    private func groupTemplates(_ ts: [T]) -> [BodyPartGrouping.Group<T>] {
        BodyPartGrouping.templates(ts) { $0.parts.first }
    }

    func testFixedGroupOrderAndEmptyGroupsDropped() {
        let ts = [T(name: "Cardio", parts: [.cardio]), T(name: "Arms", parts: [.arms]), T(name: "Legs", parts: [.legs]),
                  T(name: "Chest", parts: [.chest]), T(name: "Core", parts: [.core])]
        let groups = groupTemplates(ts)
        XCTAssertEqual(groups.map(\.bodyPart), [.legs, .chest, .arms, .core, .cardio])
        XCTAssertFalse(groups.contains { $0.items.isEmpty })
        XCTAssertEqual(BodyPartGrouping.order, [.legs, .chest, .back, .shoulders, .arms, .core, .fullBody, .cardio, .other])
        XCTAssertEqual(Set(BodyPartGrouping.order), Set(BodyPart.allCases), "every body part has a place in the order")
    }

    func testTemplateWithNoExercisesGoesToOther() {
        let groups = groupTemplates([T(name: "Empty", parts: []), T(name: "Legs", parts: [.legs])])
        XCTAssertEqual(groups.map(\.bodyPart), [.legs, .other])
        XCTAssertEqual(groups.last?.items.map(\.name), ["Empty"])
    }

    func testMixedTemplateUsesFirstExercise() {
        let groups = groupTemplates([T(name: "Mixed", parts: [.chest, .legs, .legs])])
        XCTAssertEqual(groups.map(\.bodyPart), [.chest])
        XCTAssertEqual(groups.flatMap(\.items).count, 1, "listed once only")
    }

    func testWithinGroupKeepsInputOrder() {
        let ts = [T(name: "Leg B", parts: [.legs]), T(name: "Chest A", parts: [.chest]), T(name: "Leg A", parts: [.legs]),
                  T(name: "Leg C", parts: [.legs])]
        XCTAssertEqual(groupTemplates(ts).first?.items.map(\.name), ["Leg B", "Leg A", "Leg C"])
    }

    func testEmptyInput() {
        XCTAssertTrue(groupTemplates([]).isEmpty)
        XCTAssertTrue(BodyPartGrouping.exerciseSections([E](), search: "", name: \.name, bodyPart: \.part, uses: \.uses).isEmpty)
    }

    private let library = [E(name: "Squat", part: .legs, uses: 0), E(name: "Leg Press", part: .legs, uses: 40),
                           E(name: "Calf Raise", part: .legs, uses: 0), E(name: "Leg Curl", part: .legs, uses: 90),
                           E(name: "bench press", part: .chest, uses: 0), E(name: "Abductor", part: .legs, uses: 40),
                           E(name: "Chest Press", part: .chest, uses: 7)]

    private func sections(_ search: String = "") -> [(bodyPart: BodyPart?, items: [E])] {
        BodyPartGrouping.exerciseSections(library, search: search, name: \.name, bodyPart: \.part, uses: \.uses)
    }

    func testExercisesUsedFirstThenAToZ() {
        let s = sections()
        XCTAssertEqual(s.map(\.bodyPart), [.legs, .chest])
        // Used by count (tie A-Z), then never-used A-Z (case-insensitive).
        XCTAssertEqual(s[0].items.map(\.name), ["Leg Curl", "Abductor", "Leg Press", "Calf Raise", "Squat"])
        XCTAssertEqual(s[1].items.map(\.name), ["Chest Press", "bench press"])
    }

    func testSearchFlattens() {
        let s = sections("press")
        XCTAssertEqual(s.count, 1)
        XCTAssertNil(s[0].bodyPart, "search has no body-part header")
        XCTAssertEqual(s[0].items.map(\.name), ["Leg Press", "Chest Press", "bench press"])
        XCTAssertTrue(sections("zzz").isEmpty, "no matches -> no sections, no empty header")
        XCTAssertEqual(sections("   ").count, 2, "blank search is not a search")
    }

    /// The picker also finds exercises by body part name; the Exercises tab (default) matches names only.
    func testSearchByBodyPartOnlyWhenAsked() {
        XCTAssertTrue(sections("chest").first?.items.map(\.name) == ["Chest Press"], "tab: names only")
        let picker = BodyPartGrouping.exerciseSections(library, search: "chest", name: \.name, bodyPart: \.part,
                                                       uses: \.uses, alsoMatchBodyPart: true)
        XCTAssertEqual(picker.count, 1)
        XCTAssertNil(picker[0].bodyPart)
        XCTAssertEqual(picker[0].items.map(\.name), ["Chest Press", "bench press"])
    }
}
