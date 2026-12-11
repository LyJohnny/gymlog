import GymCore
import SwiftUI

/// Front/back body outline (vendored MuscleMap artwork, `Vendor/MuscleMap`) with an exercise's primary muscles in the
/// accent colour and secondary muscles in a lighter blue. Not interactive.
enum BodyFace: CaseIterable { case front, back }

/// The outlines parsed once into view-box units (727 x 1280).
private enum BodyArt {
    struct Part { let slug: BodySlug; let path: Path }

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
            return Part(slug: part.slug, path: path)
        }
    }

    /// Finer sub-regions drawn over their parent group; the diagram works with whole groups, so they stay hidden.
    static let hidden: Set<BodySlug> = [.upperChest, .lowerChest, .innerQuad, .outerQuad, .hipFlexors, .upperAbs,
                                        .lowerAbs, .frontDeltoid, .rearDeltoid, .upperTrapezius, .lowerTrapezius, .serratus]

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

    static let primaryColor = Theme.accent
    static let secondaryColor = Theme.muscleSecondary
    static let base = Color(hex: 0x343D49)
    private static let head = Color(hex: 0x2B333D)

    init(fills: [MuscleRegion: Color], faces: [BodyFace] = BodyFace.allCases, spacing: CGFloat = 12) {
        self.fills = fills
        self.faces = faces
        self.spacing = spacing
    }

    init(primary: Set<MuscleRegion>, secondary: Set<MuscleRegion>, faces: [BodyFace] = BodyFace.allCases, spacing: CGFloat = 12) {
        var fills = Dictionary(uniqueKeysWithValues: secondary.map { ($0, Self.secondaryColor) })
        for r in primary { fills[r] = Self.primaryColor }
        self.init(fills: fills, faces: faces, spacing: spacing)
    }

    /// From muscle names as stored in exercises.json.
    init(primaryMuscles: [String], secondaryMuscles: [String], faces: [BodyFace] = BodyFace.allCases, spacing: CGFloat = 12) {
        let h = MuscleRegions.highlight(primary: primaryMuscles, secondary: secondaryMuscles)
        self.init(primary: h.primary, secondary: h.secondary, faces: faces, spacing: spacing)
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

    private func draw(_ face: BodyFace, in context: inout GraphicsContext, size: CGSize) {
        let scale = min(size.width / BodyArt.size.width, size.height / BodyArt.size.height)
        context.translateBy(x: (size.width - BodyArt.size.width * scale) / 2, y: (size.height - BodyArt.size.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        for part in BodyArt.parts(face) where !BodyArt.hidden.contains(part.slug) {
            let region = BodyArt.region(part.slug)
            let color: Color
            if let region, let fill = fills[region] {
                color = fill
            } else if part.slug == .rhomboids {
                continue // drawn over the trapezius only while highlighted
            } else {
                color = part.slug == .head || part.slug == .hair ? Self.head : Self.base
            }
            context.fill(part.path, with: .color(color))
            // A thin gap between muscles in the background colour keeps neighbouring regions readable.
            context.stroke(part.path, with: .color(Theme.bg), lineWidth: min(1.2 / scale, 4)) // capped: thumbnails are tiny
        }
    }
}

/// About-page section: the front/back diagram, a colour key, and the muscle names as chips.
struct MuscleDiagramSection: View {
    let primary: [String]
    let secondary: [String]

    var body: some View {
        let h = MuscleRegions.highlight(primary: primary, secondary: secondary)
        VStack(alignment: .leading, spacing: 10) {
            MuscleDiagram(primary: h.primary, secondary: h.secondary, spacing: 24)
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
                key("Primary", MuscleDiagram.primaryColor)
                if !h.secondary.isEmpty { key("Secondary", MuscleDiagram.secondaryColor) }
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
