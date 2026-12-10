import Foundation
import Testing
@testable import GymCore

@Suite struct MuscleRegionsTests {
    let media = try! ExerciseMedia(url: ExerciseMediaTests.folder.appending(path: "exercises.json"))

    @Test func everyMuscleNameInTheDataMapsToARegion() {
        var unmapped: Set<String> = []
        for entry in media.entries.values {
            for name in entry.primaryMuscles + entry.secondaryMuscles where MuscleRegions.regions(for: name).isEmpty {
                unmapped.insert(name)
            }
        }
        #expect(unmapped.isEmpty, "\(unmapped)")
    }

    @Test func everyExerciseHasADiagramOrAPicture() {
        for entry in media.entries.values {
            let h = MuscleRegions.highlight(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles)
            #expect(!h.primary.isEmpty, "\(entry.name) has no primary region")
            #expect(entry.steps.count >= 3, "\(entry.name) has \(entry.steps.count) steps")
        }
    }

    @Test func namesAreCaseAndSpaceInsensitiveAndUnknownIsEmpty() {
        #expect(MuscleRegions.regions(for: " Lower Back ") == [.lowerBack])
        #expect(MuscleRegions.regions(for: "lats") == [.upperBack])
        #expect(MuscleRegions.regions(for: "abdominals") == [.abs, .obliques])
        #expect(MuscleRegions.regions(for: "cardio").isEmpty)
        #expect(MuscleRegions.regions(for: "").isEmpty)
    }

    @Test func primaryWinsOverSecondary() {
        // abductors and glutes share the glute region: it must count as primary only.
        let h = MuscleRegions.highlight(primary: ["abductors"], secondary: ["glutes", "hamstrings"])
        #expect(h.primary == [.gluteal])
        #expect(h.secondary == [.hamstring])
        let none = MuscleRegions.highlight(primary: [], secondary: [])
        #expect(none.primary.isEmpty && none.secondary.isEmpty)
    }

    @Test func rawValuesMatchTheArtworkSlugs() {
        // Same spelling as Vendor/MuscleMap BodySlug (the app draws by raw value).
        let slugs: Set<String> = ["chest", "abs", "obliques", "deltoids", "biceps", "triceps", "forearm", "trapezius",
                                  "rhomboids", "gluteal", "quadriceps", "hamstring", "adductors", "calves", "neck",
                                  "upper-back", "lower-back"]
        #expect(Set(MuscleRegion.allCases.map(\.rawValue)) == slugs)
    }
}
