import CoreTransferable
import GymCore
import SwiftUI
import UniformTypeIdentifiers

/// The month or year on one card: the last page of the year, and the picture Share sends.
struct RecapSummaryCard: View {
    let recap: Recap
    let now: Date
    /// On screen: no title (it is right above) and a smaller figure, so Share fits under the card.
    var isPicture = false

    var body: some View {
        let s = recap.current
        VStack(alignment: .leading, spacing: isPicture ? 24 : 16) {
            VStack(alignment: .leading, spacing: 0) {
                if isPicture { Text(s.period.title(now: now)).sectionTitle() }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RecapHero(number: s.totals.gymDays)
                    Text(RecapText.days(s.totals.gymDays)).sectionTitle()
                }
            }
            RecapFigure(scores: s.muscleScores, size: isPicture ? CGSize(width: 256, height: 208) : CGSize(width: 224, height: 176))
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                line("Volume", RecapText.pounds(s.totals.volume))
                line("Sets", Fmt.weight(Double(s.totals.sets)))
                line("Time trained", Fmt.duration(s.activeTime))
                if let part = s.bodyParts.first, part.sets > 0 { line("Most trained", part.bodyPart.displayName) }
            }
            if let lift = s.gains.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Biggest gain: \(lift.name)").rowSub()
                    Text(RecapText.sets(lift)).appFont(17, .medium, mono: true).foregroundStyle(Theme.text)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: isPicture ? 24 : 16)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).rowTitle().foregroundStyle(Theme.textDim)
            Spacer(minLength: 0)
            Text(value).appFont(17, .medium, mono: true).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The picture as a PNG file, named after its period.
struct RecapPicture: Transferable {
    let image: UIImage
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            guard let png = picture.image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            return png
        }
        .suggestedFileName { "GymLog \($0.name).png" }
    }

    /// Always at the standard text size and 3x, whatever the phone is set to.
    @MainActor static func render(_ recap: Recap, now: Date) -> RecapPicture? {
        let view = RecapSummaryCard(recap: recap, now: now, isPicture: true)
            .frame(width: 360)
            .padding(16)
            .background(Theme.bg)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, .dark)
            .environment(\.displayScale, 3)
            .accentPalette(.pink) // rendered outside the view tree: Recap's colour set here
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage else { return nil }
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "gymlogRecapShareOut") {
            try? image.pngData()?.write(to: URL(fileURLWithPath: path))
        }
        #endif
        return RecapPicture(image: image, name: recap.current.period.title(now: now))
    }
}

struct RecapShareButton: View {
    let recap: Recap
    let now: Date
    var kind = PrimaryButtonStyle.Kind.accent
    @State private var picture: RecapPicture?

    var body: some View {
        Group {
            if let picture {
                ShareLink(item: picture, preview: SharePreview(picture.name, image: Image(uiImage: picture.image))) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .buttonStyle(.primary(kind))
        .accessibilityIdentifier("recapShare")
        .task(id: recap) { picture = RecapPicture.render(recap, now: now) }
    }

    private var label: some View { Label("Share", systemImage: "square.and.arrow.up") }
}
