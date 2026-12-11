import SwiftUI

/// Root-screen title row (Start, History, Profile, Exercises): an optional overline over a bold title (`titleFont`), with
/// trailing buttons. The first item inside the screen's scroll view, so it scrolls away (no sticky bar). Root screens
/// hide the system navigation bar.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var overline: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let overline { Overline(overline) }
                Text(title)
                    .titleFont(30)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screenTitle-\(title)")
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, overline: String? = nil) {
        self.init(title: title, overline: overline) { EmptyView() }
    }
}

/// 40 pt round icon button in the field colour (header actions: search, new, settings); 44 pt tap area.
struct HeaderIconButton: View {
    let systemImage: String
    let label: String
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 40, height: 40)
                .background(Theme.field, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier ?? label)
    }
}

/// Today as "THU · DEC 10" for header overlines.
enum HeaderDate {
    static func today(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEE · MMM d"
        return f.string(from: date).uppercased()
    }
}

/// 44 pt search field: field fill, radius 12, grey magnifier, clear button.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var identifier = "searchField"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textDim)
            TextField(prompt, text: $text)
                .appFont(16)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}
