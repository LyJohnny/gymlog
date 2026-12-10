#if DEBUG
import GymCore
import SwiftData
import UIKit

/// DEBUG launch arguments for the exercise media screens (they act on the exercise named by `-gymlogExercise`,
/// default "Chest Press (Machine)"):
/// - `-gymlogPinnedNote "<text>"` sets its machine-settings note ("" clears it).
/// - `-gymlogDebugPhoto add|remove`: "add" draws a 2000x1500 test picture and saves it through the same
///   downscale + App Group save path the photo picker uses; "remove" deletes it like Remove Photo does.
enum MediaDebug {
    @MainActor
    static func apply(context: ModelContext) {
        let defaults = UserDefaults.standard
        let note = defaults.string(forKey: "gymlogPinnedNote")
        let photo = defaults.string(forKey: "gymlogDebugPhoto")
        guard note != nil || photo != nil else { return }
        let name = defaults.string(forKey: "gymlogExercise") ?? "Chest Press (Machine)"
        var d = FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == name })
        d.fetchLimit = 1
        guard let exercise = try? context.fetch(d).first else { return }
        if let note { exercise.pinnedNote = note.isEmpty ? nil : note }
        let dir = MediaLibrary.photosDirectory
        if let old = exercise.photoFileName, photo != nil {
            ExercisePhotoFiles.remove(old, in: dir)
            exercise.photoFileName = nil
        }
        if photo == "add", let data = testPicture() {
            exercise.photoFileName = try? ExercisePhotoFiles.save(data, in: dir)
        }
        try? context.save()
    }

    private static func testPicture() -> Data? {
        let size = CGSize(width: 2000, height: 1500)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.18, green: 0.45, blue: 0.62, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let config = UIImage.SymbolConfiguration(pointSize: 600, weight: .regular)
            if let symbol = UIImage(systemName: "figure.strengthtraining.traditional", withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                symbol.draw(at: CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2))
            }
        }.pngData()
    }
}
#endif
