import GymCore
import SwiftUI

/// Front/back body outline (vendored MuscleMap artwork, `Vendor/MuscleMap`) with an exercise's primary muscles in the
/// accent colour and secondary muscles in a lighter blue. Not interactive.
enum BodyFace: CaseIterable { case front, back }

/// The outlines parsed once into view-box units (727 x 1280).
private enum BodyArt {
    struct Part { let slug: BodySlug; let path: Path; let cgPath: CGPath }

    static let size = CGSize(width: 727, height: 1280)
    static let front = parts(MaleFrontPaths.paths, .maleFront)
    static let back = parts(MaleBackPaths.paths, .maleBack)

    static func parts(_ face: BodyFace) -> [Part] { face == .front ? front : back }

    private static func parts(_ data: [BodyPartPathData], _ box: BodyViewBox) -> [Part] {
        data.map { part in
            var path = Path()
            for svg in part.allPaths {
                path.addPath(PathBuilder.buildPath(from: svg, scale: 1, offsetX: -box.origin.x, offsetY: -box.origin.y))
            }
            return Part(slug: part.slug, path: path, cgPath: path.cgPath)
        }
    }

    /// Finer sub-regions drawn over their parent group; the diagram works with whole groups, so they stay hidden.
    static let hidden: Set<BodySlug> = [.upperChest, .lowerChest, .innerQuad, .outerQuad, .hipFlexors, .upperAbs,
                                        .lowerAbs, .frontDeltoid, .rearDeltoid, .upperTrapezius, .lowerTrapezius, .serratus]

    /// Fills and outlines one face; `cg` is already scaled from view-box units by `scale`.
    static func draw(_ face: BodyFace, fills: [MuscleRegion: Color], scale: CGFloat, in cg: CGContext) {
        cg.setStrokeColor(UIColor(Theme.bg).cgColor)
        cg.setLineWidth(min(1.2 / scale, 4))
        for part in parts(face) {
            guard let color = MuscleDiagram.color(of: part.slug, fills: fills) else { continue }
            cg.setFillColor(UIColor(color).cgColor)
            cg.addPath(part.cgPath)
            cg.fillPath()
            cg.addPath(part.cgPath)
            cg.strokePath()
        }
    }

    /// The region a drawn part shows (the rotator cuff is cut out of the upper back and takes its colour).
    static func region(_ slug: BodySlug) -> MuscleRegion? {
        MuscleRegion(rawValue: slug == .rotatorCuff ? BodySlug.upperBack.rawValue : slug.rawValue)
    }
}

struct MuscleDiagram: View {
    /// Fill per region; regions not in the map are drawn neutral.
    let fills: [MuscleRegion: Color]
    var faces: [BodyFace] = BodyFace.allCases
    var spacing: CGFloat = 12

    static let base = Color(hex: 0x3A3B3E)
    private static let head = Color(hex: 0x313235)

    init(fills: [MuscleRegion: Color], faces: [BodyFace] = BodyFace.allCases, spacing: CGFloat = 12) {
        self.fills = fills
        self.faces = faces
        self.spacing = spacing
    }

    /// Main muscles in the accent, secondary ones in the dim accent.
    init(primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>, palette: AccentPalette, faces: [BodyFace] = BodyFace.allCases,
         spacing: CGFloat = 12) {
        self.init(fills: Self.fills(primary: primary, secondary: secondary, palette: palette), faces: faces, spacing: spacing)
    }

    static func fills(primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>, palette: AccentPalette) -> [MuscleRegion: Color] {
        var fills = Dictionary(uniqueKeysWithValues: secondary.map { ($0, palette.secondary) })
        for r in primary { fills[r] = palette.accent }
        return fills
    }

    /// The face showing more of the primary muscles (thumbnails show one face only).
    static func bestFace(primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>) -> BodyFace {
        func score(_ face: BodyFace, _ set: Set<MuscleRegion>) -> Int {
            Set(BodyArt.parts(face).compactMap { BodyArt.region($0.slug) }).intersection(set).count
        }
        let f = (score(.front, primary), score(.front, secondary))
        let b = (score(.back, primary), score(.back, secondary))
        return b > f ? .back : .front
    }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(faces, id: \.self) { face in
                Canvas { context, size in draw(face, in: &context, size: size) }
                    .aspectRatio(BodyArt.size, contentMode: .fit)
            }
        }
    }

    /// The colour a part is drawn in; nil = not drawn.
    fileprivate static func color(of slug: BodySlug, fills: [MuscleRegion: Color]) -> Color? {
        if BodyArt.hidden.contains(slug) { return nil }
        if let region = BodyArt.region(slug), let fill = fills[region] { return fill }
        if slug == .rhomboids { return nil } // drawn over the trapezius only while highlighted
        return slug == .head || slug == .hair ? head : base
    }

    private func draw(_ face: BodyFace, in context: inout GraphicsContext, size: CGSize) {
        let scale = min(size.width / BodyArt.size.width, size.height / BodyArt.size.height)
        context.translateBy(x: (size.width - BodyArt.size.width * scale) / 2, y: (size.height - BodyArt.size.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        for part in BodyArt.parts(face) {
            guard let color = Self.color(of: part.slug, fills: fills) else { continue }
            context.fill(part.path, with: .color(color))
            // A thin gap between muscles in the background colour keeps neighbouring regions readable.
            context.stroke(part.path, with: .color(Theme.bg), lineWidth: min(1.2 / scale, 4)) // capped: thumbnails are tiny
        }
    }
}

/// `MuscleDiagram` (front and back) as a picture, drawn once and kept. For lists: the live drawing is redrawn, path by
/// path, in every frame its row moves (opening a week in History: ~10 slow frames a tap, 1-2 without the figures).
struct MuscleFigureImage: View {
    let fills: [MuscleRegion: Color]
    let spacing: CGFloat
    let size: CGSize
    @Environment(\.displayScale) private var scale

    var body: some View {
        Image(uiImage: Self.image(Key(fills: fills, spacing: spacing, size: size, scale: scale)))
            .frame(width: size.width, height: size.height)
    }

    private struct Key: Hashable {
        let fills: [MuscleRegion: Color]
        let spacing: CGFloat, size: CGSize, scale: CGFloat
    }

    private final class CacheKey: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? CacheKey)?.key == key }
    }

    private static let cache: NSCache<CacheKey, UIImage> = {
        let c = NSCache<CacheKey, UIImage>()
        c.countLimit = 300 // ~0.2 MB each
        return c
    }()

    private static func image(_ key: Key) -> UIImage {
        let cacheKey = CacheKey(key)
        if let hit = cache.object(forKey: cacheKey) { return hit }
        let format = UIGraphicsImageRendererFormat()
        format.scale = key.scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: key.size, format: format).image { renderer in
            // Same geometry as MuscleDiagram: two equal figures, `spacing` apart, centred.
            let art = BodyArt.size, cg = renderer.cgContext
            let scale = min((key.size.width - key.spacing) / 2 / art.width, key.size.height / art.height)
            let w = art.width * scale, h = art.height * scale
            for (i, face) in BodyFace.allCases.enumerated() {
                cg.saveGState()
                cg.translateBy(x: (key.size.width - 2 * w - key.spacing) / 2 + CGFloat(i) * (w + key.spacing), y: (key.size.height - h) / 2)
                cg.scaleBy(x: scale, y: scale)
                BodyArt.draw(face, fills: key.fills, scale: scale, in: cg)
                cg.restoreGState()
            }
        }
        cache.setObject(image, forKey: cacheKey)
        return image
    }
}

/// The square picture in `ExerciseThumb`: one face of the body, always at the same zoom, moved up or down to centre the
/// main muscles. Drawn once per set of muscles and kept.
enum MuscleThumbImage {
    /// View-box units shown across the tile (the whole body is 727 x 1280).
    private static let window: CGFloat = 640

    private final class Key: NSObject {
        let muscles: ExerciseMuscles, side: CGFloat, scale: CGFloat, palette: AccentPalette
        init(_ muscles: ExerciseMuscles, _ side: CGFloat, _ scale: CGFloat, _ palette: AccentPalette) {
            (self.muscles, self.side, self.scale, self.palette) = (muscles, side, scale, palette)
        }
        override var hash: Int {
            var h = Hasher()
            h.combine(muscles.primary); h.combine(muscles.secondary); h.combine(side); h.combine(scale); h.combine(palette.accentHex)
            return h.finalize()
        }
        override func isEqual(_ object: Any?) -> Bool {
            guard let o = object as? Key else { return false }
            return o.muscles == muscles && o.side == side && o.scale == scale && o.palette == palette
        }
    }

    nonisolated(unsafe) private static let cache = NSCache<Key, UIImage>()

    /// Safe on any thread.
    static func image(_ muscles: ExerciseMuscles, side: CGFloat, scale: CGFloat, palette: AccentPalette) -> UIImage {
        let key = Key(muscles, side, scale, palette)
        if let hit = cache.object(forKey: key) { return hit }
        let face = MuscleDiagram.bestFace(primary: muscles.primary, secondary: muscles.secondary)
        let fills = MuscleDiagram.fills(primary: muscles.primary, secondary: muscles.secondary, palette: palette)
        let main = BodyArt.parts(face)
            .filter { !BodyArt.hidden.contains($0.slug) && BodyArt.region($0.slug).map(muscles.primary.contains) == true }
            .reduce(CGRect.null) { $0.union($1.cgPath.boundingBoxOfPath) }
        let half = window / 2
        let centreY = main.isNull ? half : min(max(main.midY, half), BodyArt.size.height - half)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let zoom = side / window
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let cg = renderer.cgContext
            cg.scaleBy(x: zoom, y: zoom)
            cg.translateBy(x: half - BodyArt.size.width / 2, y: half - centreY)
            BodyArt.draw(face, fills: fills, scale: zoom, in: cg)
        }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// About-page section: the front/back diagram, a colour key, and the muscle names as chips.
struct MuscleDiagramSection: View {
    let primary: [String]
    let secondary: [String]
    @Environment(\.accentPalette) private var palette

    var body: some View {
        let h = MuscleRegions.highlight(primary: primary, secondary: secondary)
        VStack(alignment: .leading, spacing: 10) {
            MuscleDiagram(primary: h.primary, secondary: h.secondary, palette: palette, spacing: 24)
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .padding(.vertical, 12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Muscle diagram")
                .accessibilityValue(description)
                .accessibilityIdentifier("muscleDiagram")
            HStack(spacing: 16) {
                key("Primary", palette.accent)
                if !h.secondary.isEmpty { key("Secondary", palette.secondary) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.textDim)
            .accessibilityHidden(true)
        }
    }

    private var description: String {
        let p = "Primary: " + primary.map(\.capitalized).joined(separator: ", ")
        return secondary.isEmpty ? p : p + ". Secondary: " + secondary.map(\.capitalized).joined(separator: ", ")
    }

    private func key(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title)
        }
    }
}

extension MuscleDiagram {
    /// Weekly load tiers (Profile "This week so far" and History weeks): none, 1-4, 5-9, 10+ weighted sets.
    static func tierColors(_ palette: AccentPalette) -> [Color] { [base, palette.heat1, palette.heat2, palette.accent] }
    static let tierLabels = ["None", "1–4 sets", "5–9", "10+"]

    static func tierFills(_ scores: [MuscleRegion: Double], palette: AccentPalette) -> [MuscleRegion: Color] {
        let colors = tierColors(palette)
        return scores.compactMapValues { score -> Color? in
            let tier = MuscleCoverage.tier(score)
            return tier > 0 ? colors[tier] : nil
        }
    }

    /// Library muscles for an exercise (custom exercises fall back to their body part).
    static func muscles(_ exercise: Exercise) -> ExerciseMuscles? {
        MuscleCoverage.muscles(for: exercise, media: MediaLibrary.media)
    }

    /// "Main: chest, triceps. Also: shoulders." for VoiceOver.
    static func spoken(_ m: ExerciseMuscles) -> String {
        func names(_ r: Set<MuscleRegion>) -> String {
            MuscleRegion.bodyOrder.filter(r.contains).map(\.displayName).joined(separator: ", ").lowercased()
        }
        if m.primary.isEmpty { return "No muscles recorded" }
        return "Main: \(names(m.primary))." + (m.secondary.isEmpty ? "" : " Also: \(names(m.secondary)).")
    }

    /// "Chest, lats, triceps; 2 more" for weeks.
    static func spoken(scores: [MuscleRegion: Double]) -> String {
        let hit = MuscleRegion.bodyOrder.filter { (scores[$0] ?? 0) > 0 }
        if hit.isEmpty { return "No muscles recorded" }
        return hit.map { "\($0.displayName.lowercased()) \(Fmt.weight((scores[$0]! * 10).rounded() / 10)) sets" }.joined(separator: ", ")
    }
}

/// What some workouts worked, as small front/back figures (History day headers, day screen, workout detail):
/// main muscles accent, secondary dim accent. One VoiceOver element: "Worked: main chest. Also: shoulders."
struct WorkedFigures: View {
    let worked: ExerciseMuscles
    var spacing: CGFloat = 4
    var label = "Muscles worked"

    /// Set in scrolling lists: a ready-made picture of this size (`MuscleFigureImage`) instead of a live drawing.
    var imageSize: CGSize?
    @Environment(\.accentPalette) private var palette

    init(workouts: [Workout], spacing: CGFloat = 4, label: String = "Muscles worked", imageSize: CGSize? = nil) {
        self.imageSize = imageSize
        worked = MuscleCoverage.worked(workouts, muscles: MuscleDiagram.muscles)
        self.spacing = spacing
        self.label = label
    }

    var body: some View {
        let diagram = MuscleDiagram(primary: worked.primary, secondary: worked.secondary, palette: palette, spacing: spacing)
        Group {
            if let imageSize {
                MuscleFigureImage(fills: diagram.fills, spacing: spacing, size: imageSize)
            } else {
                diagram
            }
        }
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(label)
            .accessibilityValue(MuscleDiagram.spoken(worked))
    }
}

/// Card with large worked figures and a Main / Secondary key (workout detail, a History day).
struct WorkedDiagramCard: View {
    let workouts: [Workout]
    let label: String
    let identifier: String
    @Environment(\.accentPalette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            WorkedFigures(workouts: workouts, spacing: 24, label: label)
                .frame(maxWidth: .infinity)
                .frame(height: 170)
                .accessibilityIdentifier(identifier)
            MuscleLegend(items: [("Main", palette.accent), ("Secondary", palette.secondary)])
                .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }
}
