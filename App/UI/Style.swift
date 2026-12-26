import SwiftUI

/// The app's type scale: big and calm. Boldness comes from size, contrast and space, never from heavy or wide faces.
/// System font only; everything goes through `appFont`, so it follows Dynamic Type.
extension View {
    /// Root tab titles, 34. Sheets and pushed settings screens use the system large title, which is the same size.
    func screenTitle() -> some View { appFont(34, .bold).tracking(-0.7).foregroundStyle(Theme.text) }
    /// The one number a screen is about, 56. At most one per screen.
    func heroFigure() -> some View { appFont(56, .bold, mono: true).tracking(-1.1).foregroundStyle(Theme.text).heroNumber() }
    /// Stat tiles, 34.
    func bigNumber() -> some View { appFont(34, .bold, mono: true).tracking(-0.7).foregroundStyle(Theme.text).heroNumber() }
    /// Card and section titles, 20.
    func sectionTitle() -> some View {
        appFont(20, .semibold).tracking(-0.3).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
    }
    /// The label of a list row, 17 medium. The colour is the row's own (`Theme.text`, or `Theme.danger` to delete).
    func rowTitle() -> some View { appFont(17, .medium) }
    /// The value at the end of a row ("2:00", "lb").
    func rowValue() -> some View { appFont(17, mono: true).foregroundStyle(Theme.textDim) }
    /// Second line under a row's label.
    func rowSub() -> some View { appFont(14).foregroundStyle(Theme.textDim) }
    /// Footers and helper text.
    func captionText() -> some View { appFont(13).foregroundStyle(Theme.textDim).lineSpacing(2) }
}

/// Spacing and row sizes of the settings-style screens.
enum Metric {
    /// Between groups on a screen.
    static let groupGap: CGFloat = 32
    /// Group label to its card.
    static let labelGap: CGFloat = 10
    static let rowHeight: CGFloat = 56
    /// Rows with an icon that open a screen.
    static let hubRowHeight: CGFloat = 64
}

/// "REST TIMER" above a group of rows. Drawn in capitals; VoiceOver and UI tests read it as written.
struct GroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .appFont(12, .semibold)
            .tracking(1.2)
            .foregroundStyle(Theme.textDim)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The arrow at the end of a row that opens something.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.textDim)
            .accessibilityHidden(true)
    }
}

/// The round X that closes a sheet, top right (the system draws the circle). For sheets with nothing to save; those
/// that have keep Cancel and Save.
struct SheetCloseItem: ToolbarContent {
    /// Leading only when the trailing side is taken (two buttons there would share one capsule).
    var placement = ToolbarItemPlacement.topBarTrailing
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            Button(action: action) { Image(systemName: "xmark").fontWeight(.semibold) }
                .tint(Theme.text)
                .accessibilityLabel("Close")
        }
    }
}
