import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How-to text and line drawings for the built-in exercises (data/exercise-media/exercises.json, bundled with the app).
public struct ExerciseMedia: Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var name: String
        public var steps: [String]
        public var tips: [String]?
        public var primaryMuscles: [String]
        public var secondaryMuscles: [String]
        /// 0-2 file names in `images/`: relaxed, then contracted position (or one picture showing both).
        public var images: [String]
        /// "Similar: Lat Pulldown (V-bar)" when the pictures show a related movement, not this exact exercise.
        public var imageNote: String?
        /// Optional default YouTube link for this exercise, used when the user has not pinned one of their own.
        public var video: String?
    }

    public let entries: [String: Entry]

    public init(url: URL) throws {
        let list = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))
        entries = Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Exact built-in name ("Chest Press (Machine)"); custom exercises have no entry.
    public func entry(named name: String) -> Entry? { entries[name] }

    /// By the exercise's stable library key, so a renamed built-in keeps its pictures. Custom exercises: nil.
    public func entry(for exercise: Exercise) -> Entry? { exercise.mediaKey.flatMap { entries[$0] } }
}

extension Exercise {
    /// `libraryKey`, or (before the launch backfill has run) the name of a non-custom exercise.
    public var mediaKey: String? { libraryKey ?? (isCustom ? nil : name) }
}

/// The user's own exercise photos: downscaled JPEGs in one folder (the App Group container in the app).
public enum ExercisePhotoFiles {
    /// Longest edge of a saved photo, in pixels.
    public static let maxPixel = 1200

    /// Any image data (HEIC, JPEG, PNG) -> upright JPEG no larger than `maxPixel` on its long edge. nil if unreadable.
    public static func downscaledJPEG(_ data: Data, maxPixel: Int = maxPixel, quality: Double = 0.8) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Saves a downscaled copy and returns its new file name (store only this on the exercise).
    public static func save(_ data: Data, in directory: URL) throws -> String {
        guard let jpeg = downscaledJPEG(data) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).jpg"
        try jpeg.write(to: directory.appending(path: name), options: .atomic)
        return name
    }

    public static func remove(_ name: String, in directory: URL) {
        try? FileManager.default.removeItem(at: directory.appending(path: name))
    }

    /// Empties the folder (keeps the folder itself).
    public static func removeAll(in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}
