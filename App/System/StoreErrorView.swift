import GymCore
import SwiftUI

/// Shown instead of crashing when the store can't be opened. The store file is never deleted, reset or moved: it is
/// left exactly as it was, a copy can be shared out, and backups from earlier builds sit in `Backups/` beside it.
struct StoreErrorView: View {
    let message: String
    let retry: () -> Void
    private let files = AppStore.storeFiles

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Theme.danger)
                Text("GymLog couldn't open your data")
                    .appFont(24, .bold)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Your data file was not changed or deleted. Try again, or share a copy of it to keep it safe.")
                    .appFont(15)
                    .foregroundStyle(Theme.textDim)
                Text(message)
                    .appFont(13, mono: true)
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .insetField(padding: 12)
                    .accessibilityIdentifier("storeErrorMessage")
                Button("Try Again", action: retry)
                    .buttonStyle(.primary(.accent))
                    .accessibilityIdentifier("storeRetry")
                if !files.isEmpty {
                    ShareLink(items: files) {
                        Text("Share a Copy of the Data File").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primary(.tint))
                    .accessibilityIdentifier("storeShare")
                }
            }
            .padding(24)
        }
        .background(Theme.bg)
        .accessibilityIdentifier("storeErrorView")
    }
}

/// Failed saves (`ModelContext.saveOrReport`) collected for the banner.
@MainActor @Observable
final class SaveFailures {
    static let shared = SaveFailures()
    private(set) var message: String?
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .gymlogSaveFailed, object: nil, queue: .main) { note in
            let text = note.userInfo?["message"] as? String ?? "Unknown error"
            MainActor.assumeIsolated { SaveFailures.shared.message = text }
        }
    }

    func dismiss() { message = nil }
}

/// Red banner that stays until closed: "Couldn't save". The change is still in memory and the next save retries it.
struct SaveErrorBanner: View {
    /// Room left above it (the workout sheet keeps its Timer / Pause / Finish row uncovered).
    var topInset: CGFloat = 8
    @State private var failures = SaveFailures.shared

    var body: some View {
        if let message = failures.message {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Couldn't save your last change")
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.text)
                    Text("Keep GymLog open; it tries again on your next change. \(message)")
                        .appFont(13)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
                Button { failures.dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Dismiss")
                .padding(.vertical, -10)
                .padding(.trailing, -10)
            }
            .padding(14)
            .background(Theme.dangerBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.danger.opacity(0.5), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, topInset)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("saveErrorBanner")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
