import Foundation
import SwiftData
import Testing
@testable import GymCore

/// The watch gets the templates in the order of the phone's Start tab.
struct TemplateOrderTests {
    private let now = Date(timeIntervalSinceReferenceDate: 8e8)

    private func setUp() throws -> (ModelContext, UserDefaults) {
        let ctx = ModelContext(try GymStore.makeContainer(inMemory: true))
        // Stored order is deliberately not the shown one.
        for (i, (name, part, days)) in [("Curl", BodyPart.arms, 1.0), ("Bench", .chest, 5), ("Squat", .legs, 9), ("Leg Press", .legs, 2)].enumerated() {
            let e = Exercise(name: name + " ex", category: .machine, bodyPart: part)
            ctx.insert(e)
            let t = WorkoutTemplate(name: name, sortOrder: i)
            t.lastPerformedAt = now.addingTimeInterval(-days * 86_400)
            ctx.insert(t)
            t.exercises.append(TemplateExercise(order: 0, exercise: e))
        }
        try ctx.save()
        return (ctx, try #require(UserDefaults(suiteName: "TemplateOrderTests-\(UUID().uuidString)")))
    }

    private func names(_ ctx: ModelContext, _ d: UserDefaults) -> [String] {
        TemplateOrder.asOnStart(in: ctx, defaults: d, now: now).map(\.name)
    }

    @Test func bodyPartsThenMostRecent() throws {
        let (ctx, d) = try setUp()
        #expect(names(ctx, d) == ["Leg Press", "Squat", "Bench", "Curl"])
    }

    @Test func doneTodayGoesLastInItsGroup() throws {
        let (ctx, d) = try setUp()
        let w = Workout(name: "Leg Press", startedAt: now.addingTimeInterval(-600), endedAt: now)
        ctx.insert(w)
        try ctx.save()
        #expect(names(ctx, d) == ["Squat", "Leg Press", "Bench", "Curl"])
    }

    @Test func followsTheMenu() throws {
        let (ctx, d) = try setUp()
        d.set("recent", forKey: TemplateOrder.groupingKey) // "One List"
        #expect(names(ctx, d) == ["Curl", "Leg Press", "Bench", "Squat"])
        d.set("name", forKey: TemplateOrder.sortKey)
        #expect(names(ctx, d) == ["Bench", "Curl", "Leg Press", "Squat"])
        d.set("custom", forKey: TemplateOrder.sortKey)
        #expect(names(ctx, d) == ["Curl", "Bench", "Squat", "Leg Press"])
        d.set("bodyPart", forKey: TemplateOrder.groupingKey)
        #expect(names(ctx, d) == ["Squat", "Leg Press", "Bench", "Curl"])
    }
}
