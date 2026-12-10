import SwiftUI

/// Settings > Credits: the attribution text from the bundled exercise-media/CREDITS.md (CC BY-SA 4.0 requires it).
struct CreditsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(Self.blocks(MediaLibrary.credits).enumerated()), id: \.offset) { _, block in
                    if block.hasPrefix("# ") {
                        Text(block.dropFirst(2)).font(.title3.weight(.bold))
                    } else if block.hasPrefix("## ") {
                        Text(block.dropFirst(3)).font(.headline).padding(.top, 8)
                    } else if block.hasPrefix("- ") {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("•").foregroundStyle(Theme.textDim)
                            Text(Self.inline(String(block.dropFirst(2))))
                        }
                    } else {
                        Text(Self.inline(block))
                    }
                }
            }
            .font(.callout)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Credits")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Markdown lines -> headings, bullets and paragraphs (wrapped lines joined). Stops at the maintainer-only
    /// "Rebuilding" section.
    static func blocks(_ text: String) -> [String] {
        var blocks: [String] = []
        var startsNew = true
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## Rebuilding") { break }
            if line.isEmpty { startsNew = true; continue }
            if startsNew || line.hasPrefix("#") || line.hasPrefix("- ") || blocks.last?.hasPrefix("#") == true {
                blocks.append(line)
            } else {
                blocks[blocks.count - 1] += " " + line
            }
            startsNew = false
        }
        return blocks
    }

    private static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s)) ?? AttributedString(s)
    }
}
