import Foundation
import ImageIO
import SwiftData
import Testing
@testable import GymCore

/// Stable `libraryKey`: media survives a rename; old stores are backfilled; photo files go with deleted data.
@Suite struct LibraryKeyTests {
    let media = try! ExerciseMedia(url: ExerciseMediaTests.folder.appending(path: "exercises.json"))

    private func exercise(_ name: String, _ context: ModelContext) throws -> Exercise? {
        try context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == name })).first
    }

    @Test func seedSetsKeyAndRenameKeepsMedia() throws {
        let context = try makeContext()
        try ExerciseLibrary.seed(into: context)
        let lat = try #require(try exercise("Lat Pulldown (Cable)", context))
        #expect(lat.libraryKey == "Lat Pulldown (Cable)")
        lat.name = "Wide Pulldown"
        try context.save()
        #expect(media.entry(for: lat)?.name == "Lat Pulldown (Cable)")
        // Seeding again must not bring the original name back as a second exercise.
        #expect(try ExerciseLibrary.seed(into: context) == 0)
        #expect(try exercise("Lat Pulldown (Cable)", context) == nil)
        #expect(lat.libraryKey == "Lat Pulldown (Cable)")
    }

    @Test func backfillsOldStoreByCurrentNameOnlyForBuiltIns() throws {
        let context = try makeContext()
        // Rows written before the key existed: no libraryKey.
        let face = Exercise(name: "Face Pull (Cable)", category: .cable, bodyPart: .shoulders)
        let custom = Exercise(name: "My Curl", category: .cable, bodyPart: .arms, isCustom: true)
        let imported = Exercise(name: "Some Strong Exercise", category: .machine, bodyPart: .other)
        [face, custom, imported].forEach(context.insert)
        try context.save()
        #expect(face.libraryKey == nil)
        let added = try ExerciseLibrary.seed(into: context)
        #expect(added == ExerciseLibrary.items.count - 1)
        #expect(face.libraryKey == "Face Pull (Cable)")
        #expect(custom.libraryKey == nil)
        #expect(imported.libraryKey == nil)
        // Second run: zero new effects.
        #expect(try ExerciseLibrary.seed(into: context) == 0)
        #expect(try count(Exercise.self, context) == ExerciseLibrary.items.count + 2)
    }

    @Test func customExerciseWithABuiltInNameHasNoMediaAndDoesNotCrash() throws {
        let context = try makeContext()
        try ExerciseLibrary.seed(into: context)
        let face = try #require(try exercise("Face Pull (Cable)", context))
        face.name = "Rope Face Pull"
        let custom = Exercise(name: "Face Pull (Cable)", category: .cable, bodyPart: .shoulders, isCustom: true)
        context.insert(custom)
        try context.save()
        #expect(try ExerciseLibrary.seed(into: context) == 0)
        #expect(custom.libraryKey == nil)
        #expect(media.entry(for: custom) == nil)
        #expect(media.entry(for: face)?.name == "Face Pull (Cable)")
    }

    @Test func importSetsKeyForLibraryNames() throws {
        let context = try makeContext()
        let csv = header + "2024-01-01 10:00:00,Pull,1h,Lat Pulldown (Cable),1,100,10,,,,,\n"
            + "2024-01-01 10:00:00,Pull,1h,Odd Thing,1,50,10,,,,,\n"
        _ = try StrongCSVImporter.run(csv, context: context, timeZone: newYork)
        #expect(try exercise("Lat Pulldown (Cable)", context)?.libraryKey == "Lat Pulldown (Cable)")
        #expect(try exercise("Odd Thing", context)?.libraryKey == nil)
    }

    @Test func deleteAllAndDeleteExerciseRemovePhotoFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "photos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let context = try makeContext()
        try ExerciseLibrary.seed(into: context)
        let png = try #require(Self.png())
        let a = try #require(try exercise("Leg Press", context))
        let b = try #require(try exercise("Face Pull (Cable)", context))
        a.photoFileName = try ExercisePhotoFiles.save(png, in: dir)
        b.photoFileName = try ExercisePhotoFiles.save(png, in: dir)
        // An orphan left by an older build.
        try png.write(to: dir.appending(path: "orphan.jpg"))
        try context.save()
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 3)

        let bPhoto = try #require(b.photoFileName)
        try DataReset.delete(b, context: context, photosDirectory: dir)
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: bPhoto).path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2)

        try DataReset.deleteAll(context: context, photosDirectory: dir)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
        #expect(try count(Exercise.self, context) == ExerciseLibrary.items.count)
        // Missing folder: no throw.
        try FileManager.default.removeItem(at: dir)
        try DataReset.deleteAll(context: context, photosDirectory: dir)
    }

    static func png() -> Data? {
        guard let ctx = CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
