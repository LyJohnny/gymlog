import Foundation

/// Body-diagram regions (raw values match the vendored MuscleMap artwork's slugs).
public enum MuscleRegion: String, CaseIterable, Sendable {
    case chest, abs, obliques, deltoids, biceps, triceps, forearm, trapezius, rhomboids, gluteal, quadriceps
    case hamstring, adductors, calves, neck
    case upperBack = "upper-back"
    case lowerBack = "lower-back"
}

public enum MuscleRegions {
    /// Every muscle name the exercise data may use (exercises.json; the media build script checks the same list).
    public static let table: [String: [MuscleRegion]] = [
        "chest": [.chest],
        "shoulders": [.deltoids],
        "triceps": [.triceps],
        "biceps": [.biceps],
        "forearms": [.forearm],
        "lats": [.upperBack],
        "middle back": [.rhomboids],
        "traps": [.trapezius],
        "lower back": [.lowerBack],
        "abdominals": [.abs, .obliques],
        "glutes": [.gluteal],
        // Hip abductors (glute medius) sit in the glute region of the drawing.
        "abductors": [.gluteal],
        "adductors": [.adductors],
        "quadriceps": [.quadriceps],
        "hamstrings": [.hamstring],
        "calves": [.calves],
        "neck": [.neck],
    ]

    /// Regions for one muscle name ("Lower Back" and "lower back" both work); unknown names map to nothing.
    public static func regions(for muscle: String) -> [MuscleRegion] {
        table[muscle.trimmingCharacters(in: .whitespaces).lowercased()] ?? []
    }

    /// Primary and secondary regions for an exercise; a region that is primary is never also listed as secondary.
    public static func highlight(primary: [String], secondary: [String]) -> (primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>) {
        let p = Set(primary.flatMap(regions(for:)))
        return (p, Set(secondary.flatMap(regions(for:))).subtracting(p))
    }
}
