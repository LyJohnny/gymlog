import Foundation
import ImageIO
import Testing
@testable import GymCore

struct ExerciseMediaTests {
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() // GymCore
        .deletingLastPathComponent().deletingLastPathComponent() // repo root
        .appending(path: "data/exercise-media")

    @Test func decodesTheBundledFile() throws {
        let media = try ExerciseMedia(url: Self.folder.appending(path: "exercises.json"))
        #expect(media.entries.count == 158)
        let chest = try #require(media.entry(named: "Chest Press (Machine)"))
        #expect(chest.images == ["chest-press-machine-0.png", "chest-press-machine-1.png"])
        #expect(chest.steps.count == 4)
        #expect(chest.primaryMuscles == ["chest"])
        #expect(media.entry(named: "Triceps Extension (Machine)")?.tips?.isEmpty == false)
    }

    @Test func similarPicturesAreLabelledAndTricepsExtensionIsOverhead() throws {
        let media = try ExerciseMedia(url: Self.folder.appending(path: "exercises.json"))
        let lat = try #require(media.entry(named: "Lat Pulldown (Cable)"))
        #expect(lat.imageNote == "Similar: Lat Pulldown (V-bar)")
        #expect(lat.images.count == 2)
        #expect(media.entry(named: "Chest Press (Machine)")?.imageNote == nil)
        let tri = try #require(media.entry(named: "Triceps Extension"))
        #expect(tri.steps.contains { $0.contains("face away from the stack") })
        #expect(tri.tips?.first?.contains("pushdown") == true)
        let face = try #require(media.entry(named: "Face Pull (Cable)"))
        #expect(face.images.isEmpty && face.steps.count >= 3)
        for entry in media.entries.values where entry.imageNote != nil {
            #expect(entry.imageNote!.hasPrefix("Similar: ") && !entry.images.isEmpty, "\(entry.name)")
        }
    }

    @Test func everyImageExistsAndEntriesHaveAtMostTwo() throws {
        let media = try ExerciseMedia(url: Self.folder.appending(path: "exercises.json"))
        for entry in media.entries.values {
            #expect(entry.images.count <= 2, "\(entry.name)")
            for file in entry.images {
                #expect(FileManager.default.fileExists(atPath: Self.folder.appending(path: "images/\(file)").path), "\(file)")
            }
        }
    }

    @Test func unknownOrDifferentlyCasedNameIsNil() throws {
        let media = try ExerciseMedia(url: Self.folder.appending(path: "exercises.json"))
        #expect(media.entry(named: "My Custom Curl") == nil)
        #expect(media.entry(named: "") == nil)
        #expect(media.entry(named: "chest press (machine)") == nil)
    }

    @Test func savedPhotoIsDownscaledJPEGAndRemoveDeletesIt() throws {
        // A 2400x1600 PNG must come back as a JPEG with a 1200 px long edge.
        let big = try makePNG(width: 2400, height: 1600)
        let dir = FileManager.default.temporaryDirectory.appending(path: "photos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let name = try ExercisePhotoFiles.save(big, in: dir)
        let url = dir.appending(path: name)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 1200)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 800)
        ExercisePhotoFiles.remove(name, in: dir)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func smallPhotoIsNotUpscaledAndGarbageThrows() throws {
        let small = try makePNG(width: 300, height: 200)
        let jpeg = try #require(ExercisePhotoFiles.downscaledJPEG(small))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 300)
        #expect(ExercisePhotoFiles.downscaledJPEG(Data("not an image".utf8)) == nil)
        #expect(throws: (any Error).self) { try ExercisePhotoFiles.save(Data([1, 2, 3]), in: FileManager.default.temporaryDirectory) }
    }

    private func makePNG(width: Int, height: Int) throws -> Data {
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(ctx.makeImage())
        let out = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }
}
