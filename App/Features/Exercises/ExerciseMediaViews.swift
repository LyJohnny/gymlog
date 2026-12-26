import GymCore
import ImageIO
import PhotosUI
import SwiftData
import SwiftUI

/// Bundled drawings/how-tos (`exercise-media/` folder in the app) and the user's own photos (App Group).
enum MediaLibrary {
    static let folder = Bundle.main.url(forResource: "exercise-media", withExtension: nil)
    /// Decoded on first use (static lets are lazy and thread-safe); RootView warms it up off the main thread.
    static let media: ExerciseMedia? = folder.flatMap { try? ExerciseMedia(url: $0.appending(path: "exercises.json")) }
    /// The drawings are black line art on opaque white: shown on a white card (same white, so no inner box), never inverted.
    static let paper = Color.white

    static var photosDirectory: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: GymStore.appGroupID)
            ?? URL.documentsDirectory
        return base.appending(path: "ExercisePhotos")
    }

    static func entry(for exercise: Exercise) -> ExerciseMedia.Entry? { media?.entry(for: exercise) }

    static func drawings(for exercise: Exercise) -> [URL] {
        guard let folder, let entry = entry(for: exercise) else { return [] }
        return entry.images.map { folder.appending(path: "images/\($0)") }
    }

    static func photo(for exercise: Exercise) -> URL? {
        exercise.photoFileName.map { photosDirectory.appending(path: $0) }
    }

    /// Own photo first, then the drawings (relaxed, contracted).
    static func pictures(for exercise: Exercise) -> [URL] {
        (photo(for: exercise).map { [$0] } ?? []) + drawings(for: exercise)
    }

    /// List thumbnails: only an exact drawing. A "Similar" one can show other equipment, so those rows get the muscle
    /// figure instead (the detail screen still shows the drawing with its "Similar: ..." caption).
    static func exactDrawing(for exercise: Exercise) -> URL? {
        entry(for: exercise)?.imageNote == nil ? drawings(for: exercise).first : nil
    }

    static var credits: String {
        folder.flatMap { try? String(contentsOf: $0.appending(path: "CREDITS.md"), encoding: .utf8) } ?? ""
    }
}

/// Decodes and downsamples pictures off the main thread; keeps the results in memory. `lightOnDark` turns the black
/// line art on white into white lines on nothing, for the dark thumbnail tile (done once here, so rows need no blending).
enum MediaImages {
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()

    private static func key(_ url: URL, _ maxPixel: Int, _ lightOnDark: Bool) -> NSString {
        "\(url.path)#\(maxPixel)\(lightOnDark ? "#light" : "")" as NSString
    }

    static func cached(_ url: URL, maxPixel: Int, lightOnDark: Bool = false) -> UIImage? {
        cache.object(forKey: key(url, maxPixel, lightOnDark))
    }

    static func load(_ url: URL, maxPixel: Int, lightOnDark: Bool = false) async -> UIImage? {
        let key = key(url, maxPixel, lightOnDark)
        if let hit = cache.object(forKey: key) { return hit }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                  ] as CFDictionary) else { return nil }
            return (lightOnDark ? whiteLines(cg) : cg).map { UIImage(cgImage: $0) }
        }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    /// White, as opaque as the drawing is dark.
    private static func whiteLines(_ cg: CGImage) -> CGImage? {
        let (w, h) = (cg.width, cg.height)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        guard let grey = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        grey.setFillColor(gray: 1, alpha: 1)
        grey.fill(rect)
        grey.draw(cg, in: rect)
        guard let from = grey.data?.assumingMemoryBound(to: UInt8.self),
              let to = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for i in 0..<(w * h) {
            let v = 255 - from[i]
            for c in 0..<4 { to[i * 4 + c] = v }
        }
        return out.makeImage()
    }
}

/// One picture filling its frame: a drawing fits on the light card, a photo fills it.
private struct MediaPicture: View {
    let url: URL
    let isPhoto: Bool
    let maxPixel: Int
    var inset: CGFloat = 2
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            MediaLibrary.paper
            if let image {
                if isPhoto {
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
                } else {
                    Image(uiImage: image).resizable().scaledToFit().padding(inset)
                }
            }
        }
        .task(id: url) { image = await MediaImages.load(url, maxPixel: maxPixel) }
    }
}

/// A bundled drawing as white lines, for the dark thumbnail tile.
private struct DrawingThumb: View {
    let url: URL
    let maxPixel: Int
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image = image ?? MediaImages.cached(url, maxPixel: maxPixel, lightOnDark: true) {
                Image(uiImage: image).resizable().scaledToFit().padding(3)
            }
        }
        .task(id: url) { image = await MediaImages.load(url, maxPixel: maxPixel, lightOnDark: true) }
    }
}

/// The thumbnail of every exercise row: one dark tile, always the same size, corners and edge. On it: an own photo, else
/// the exercise's exact drawing as light lines, else the body zoomed in on the muscles it works, else its initial.
struct ExerciseThumb: View {
    let exercise: Exercise?
    var size: CGFloat = Self.listSize
    /// UI tests: exposes the thumbnail as "<identifier>-picture" (photo or drawing), "-diagram" or "-letter". Hidden from VoiceOver otherwise.
    var identifier: String?
    @Environment(\.displayScale) private var scale

    static let listSize: CGFloat = 44
    static let radius: CGFloat = 10
    static let tile = Theme.field

    private enum Art {
        case photo(URL), drawing(URL), diagram(ExerciseMuscles), letter(String)
        var name: String {
            switch self {
            case .photo, .drawing: "picture"
            case .diagram: "diagram"
            case .letter: "letter"
        }
        }
    }

    private var art: Art {
        guard let exercise else { return .letter("?") }
        if let photo = MediaLibrary.photo(for: exercise) { return .photo(photo) }
if let drawing = MediaLibrary.exactDrawing(for: exercise) { return .drawing(drawing) }
        if let muscles = MuscleDiagram.muscles(exercise), !muscles.primary.isEmpty { return .diagram(muscles) }
        return .letter(exercise.name.prefix(1).uppercased())
    }

    var body: some View {
        let art = art
        ZStack {
            Self.tile
            switch art {
            case .photo(let url):
                MediaPicture(url: url, isPhoto: true, maxPixel: Int(size * 3))
            case .drawing(let url):
                DrawingThumb(url: url, maxPixel: Int(size * 3))
            case .diagram(let muscles):
                Image(uiImage: MuscleThumbImage.image(muscles, side: size, scale: scale))
            case .letter(let letter):
                Text(letter)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous).strokeBorder(Theme.stroke))
        .accessibilityElement()
        .accessibilityLabel("Exercise picture")
        .accessibilityHidden(identifier == nil)
        .accessibilityIdentifier(identifier.map { "\($0)-\(art.name)" } ?? "")
    }

    /// Draws the figures of these exercises ahead of time, off the main thread, so scrolling finds them ready.
    @MainActor static func prepare(_ exercises: [Exercise], scale: CGFloat) {
        let muscles = exercises.compactMap(MuscleDiagram.muscles).filter { !$0.primary.isEmpty }
        Task.detached(priority: .utility) {
            for m in muscles { _ = MuscleThumbImage.image(m, side: listSize, scale: scale) }
        }
    }
}

/// Strong-style "?" button (template preview rows).
struct HowToButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("?")
                .appFont(18, .semibold)
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 30)
                .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("How to")
    }
}

/// The About content as a sheet ("?" in the template preview, "How To" in the workout's exercise menu).
struct ExerciseAboutSheet: View {
    let exercise: Exercise
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { ExerciseAboutView(exercise: exercise).padding(16) }
                .background(Theme.bg)
                .navigationTitle(exercise.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(Theme.bg)
    }
}

/// Pictures (tap to flip), own-photo actions, machine settings, how-to steps, tips and muscles.
struct ExerciseAboutView: View {
    @Bindable var exercise: Exercise
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var pickerItem: PhotosPickerItem?
    @State private var askRemove = false
    @State private var photoError: String?

    var body: some View {
        let entry = MediaLibrary.entry(for: exercise)
        VStack(alignment: .leading, spacing: 18) {
            let pictures = MediaLibrary.pictures(for: exercise)
            if !pictures.isEmpty {
                pictureCard(pictures, note: entry?.imageNote)
            } else if let entry, !entry.primaryMuscles.isEmpty {
                // No picture at all: the muscle diagram takes the picture's place at the top.
                MuscleDiagramSection(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles)
            }
            // Add Photo and Watch Video side by side; Remove Photo under them when there is a photo.
            ExerciseVideoButtons(exercise: exercise, leading: AnyView(photoPicker))
            if exercise.photoFileName != nil {
                Button("Remove Photo", role: .destructive) { askRemove = true }
                    .buttonStyle(.primary(.danger, fullWidth: false))
                    .accessibilityIdentifier("removePhoto")
            }
            pinnedNoteField
            if let entry, !entry.steps.isEmpty {
                section("Instructions") {
                    ForEach(Array(entry.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.callout.weight(.bold)).foregroundStyle(Theme.accent)
                                .frame(minWidth: 16, alignment: .trailing)
                            Text(step).font(.callout).foregroundStyle(Theme.text)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let tips = entry.tips, !tips.isEmpty {
                    section("Tips") {
                        ForEach(tips, id: \.self) { tip in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("•").foregroundStyle(Theme.textDim)
                                Text(tip)
                            }
                            .font(.callout).foregroundStyle(Theme.text)
                        }
                    }
                }
            } else {
                Text("No instructions for this exercise yet")
                    .font(.callout).foregroundStyle(Theme.textDim)
            }
            if let entry {
                if !pictures.isEmpty, !entry.primaryMuscles.isEmpty {
                    section("Muscles") {
                        MuscleDiagramSection(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles)
                    }
                }
                muscles("Primary muscles", entry.primaryMuscles)
                muscles("Secondary muscles", entry.secondaryMuscles)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: exercise.photoFileName) { _, _ in page = 0 }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    photoError = "Couldn't read that photo."
                    return
                }
                setPhoto(data)
            }
        }
        .confirmationDialog("Remove your photo?", isPresented: $askRemove, titleVisibility: .visible) {
            Button("Remove Photo", role: .destructive) { removePhoto() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The drawing shows again, if there is one.")
        }
        .alert("Photo not saved", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(photoError ?? "") }
        .onDisappear { context.saveOrReport() }
    }

    // MARK: Pictures

    private func pictureCard(_ pictures: [URL], note: String?) -> some View {
        let index = min(page, pictures.count - 1)
        let isPhoto = exercise.photoFileName != nil && index == 0
        return VStack(alignment: .leading, spacing: 6) {
            pictureButton(pictures, index: index, isPhoto: isPhoto)
            // A related movement's drawing must never pass as this exercise: say so under it.
            if let note, !isPhoto {
                Label(note, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.textDim)
                    .accessibilityIdentifier("similarCaption")
            }
        }
    }

    private func pictureButton(_ pictures: [URL], index: Int, isPhoto: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { page = (index + 1) % pictures.count }
        } label: {
            MediaPicture(url: pictures[index], isPhoto: isPhoto, maxPixel: 1200, inset: 14)
                .id(pictures[index])
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                .frame(maxWidth: .infinity)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if pictures.count > 1 {
                        Text("\(index + 1)/\(pictures.count)")
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.bg.opacity(0.7), in: Capsule())
                            .padding(10)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .allowsHitTesting(pictures.count > 1) // not .disabled: that would dim a single picture
        .accessibilityLabel(drawingLabel(pictures, index: index, isPhoto: isPhoto))
        .accessibilityValue("\(index + 1) of \(pictures.count)")
        .accessibilityHint(pictures.count > 1 ? "Shows the next picture" : "")
        .accessibilityIdentifier("aboutPicture")
    }

    private func drawingLabel(_ pictures: [URL], index: Int, isPhoto: Bool) -> String {
        if isPhoto { return "Your photo" }
        let first = exercise.photoFileName == nil ? 0 : 1
        if pictures.count - first == 1 { return "Drawing" }
        return index == first ? "Drawing, start position" : "Drawing, end position"
    }

    private var photoPicker: some View {
        PhotosPicker(selection: $pickerItem, matching: .images) {
            Label(exercise.photoFileName == nil ? "Add Photo" : "Change Photo", systemImage: "photo").lineLimit(1)
        }
        .buttonStyle(.primary(.tint))
        .accessibilityIdentifier("addPhoto")
    }

    private var pinnedNoteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Machine settings").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textDim)
            TextField("e.g. Seat 4, pin 7", text: Binding(
                get: { exercise.pinnedNote ?? "" },
                set: { exercise.pinnedNote = $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }))
                .font(.callout)
                .submitLabel(.done)
                .onSubmit { context.saveOrReport() }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                .accessibilityIdentifier("pinnedNoteField")
        }
    }

    // MARK: Text

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(Theme.text)
            content()
        }
    }

    @ViewBuilder private func muscles(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textDim)
                ChipFlow(spacing: 6) {
                    ForEach(names, id: \.self) { name in
                        Text(name.capitalized)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.field, in: Capsule())
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Photo files

    private func setPhoto(_ data: Data) {
        let dir = MediaLibrary.photosDirectory
        Task {
            do {
                let name = try await Task.detached { try ExercisePhotoFiles.save(data, in: dir) }.value
                if let old = exercise.photoFileName { ExercisePhotoFiles.remove(old, in: dir) }
                exercise.photoFileName = name
                try context.save()
            } catch {
                photoError = "That image couldn't be saved."
            }
        }
    }

    private func removePhoto() {
        guard let name = exercise.photoFileName else { return }
        ExercisePhotoFiles.remove(name, in: MediaLibrary.photosDirectory)
        exercise.photoFileName = nil
        context.saveOrReport()
    }
}

/// Wrapping row of chips (muscle names); grows taller instead of clipping at large text sizes.
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.indices + [i], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([i], size.width, size.height))
            }
        }
        return rows
    }
}
