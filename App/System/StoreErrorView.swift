import GymCore
import SwiftData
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
        .screenBackground()
        .accessibilityIdentifier("storeErrorView")
    }
}

/// Failed saves (`ModelContext.saveOrReport`, lock-screen buttons): tries them again (`SaveRetry`) and says so in the banner.
/// The loop ends when any save of that context goes through, after 12 tries, or when a restore replaces the store
/// (`stop`). In the background it pauses with the app.
@MainActor @Observable
final class SaveFailures {
    static let shared = SaveFailures()

    enum Notice: Equatable { case trying, gaveUp, lostSet, lostRest }

    /// What the banner says; nil = no banner.
    var notice: Notice? {
        switch retry.phase {
        case .trying: isHidden ? nil : .trying
        case .gaveUp: isHidden ? nil : .gaveUp
        case .idle: lost
        }
    }

    private var retry = SaveRetry()
    /// He closed the banner. The tries go on; it comes back if they end without success, or with the next failed save.
    private var isHidden = false
    /// A lock-screen change that died with an earlier process.
    private var lost: Notice?
    @ObservationIgnored private weak var context: ModelContext?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {}

    /// Once per launch, before the first save.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .gymlogSaveFailed, object: nil, queue: .main) { note in
                let context = note.object as? ModelContext
                MainActor.assumeIsolated { SaveFailures.shared.failed(in: context) }
            },
            center.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
                guard Thread.isMainThread, let context = note.object as? ModelContext else { return }
                MainActor.assumeIsolated { SaveFailures.shared.saved(context) }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SaveFailures.shared.checkLockScreen() }
            },
        ]
    }

    /// Nothing is left to save to: the store was replaced.
    func stop() {
        retry.stop()
        loop?.cancel()
        loop = nil
        context = nil
    }

    /// The banner's Retry: at once, then every 5 s again.
    func retryNow() {
        guard retry.retryTapped() else { return }
        isHidden = false
        if tryAgain() { startLoop() }
    }

    func dismiss() {
        if retry.phase == .idle {
            LockScreenFailureStore().clear()
            lost = nil
        } else {
            isHidden = true
        }
    }

    private func failed(in failing: ModelContext?) {
        isHidden = false
        guard let failing else { return checkLockScreen() }
        context = failing
        if retry.saveFailed() { startLoop() }
    }

    private func saved(_ saved: ModelContext) {
        if retry.phase != .idle, saved === context {
            stop()
            LockScreenFailureStore().settle(in: saved) // its tick was among the changes; one from an earlier run may not be
            DispatchQueue.main.async { self.checkLockScreen() }
        } else if lost != nil {
            DispatchQueue.main.async { self.checkLockScreen() } // he may just have ticked it again
        }
    }

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: .seconds(SaveRetry.interval))
                guard !Task.isCancelled, let self else { return }
                guard self.tryAgain() else { return }
            } while true
        }
    }

    /// One try. True: go on.
    private func tryAgain() -> Bool {
        guard let context, !SharedStoreAccess.isReplacing else {
            stop()
            checkLockScreen()
            return false
        }
        let goesOn: Bool
        do {
            try context.save() // success also arrives in `saved`, which stops everything
            goesOn = retry.tried(saved: true)
            if retry.phase == .idle { stop() }
        } catch {
            NSLog("[save] try \(retry.tries + 1) failed: \(error)")
            goesOn = retry.tried(saved: false)
        }
        if retry.phase == .gaveUp { isHidden = false }
        return goesOn
    }

    private func checkLockScreen() {
        guard retry.phase == .idle else { return }
        let store = LockScreenFailureStore()
        guard store.isNoted, let context = try? SharedStoreAccess.readContext() else { lost = nil; return }
        switch store.missing(in: context) {
        case .set: lost = .lostSet
        case .rest: lost = .lostRest
        case nil:
            store.clear()
            lost = nil
        }
    }
}

/// Red banner while a change is not on disk. Closing it does not stop the tries.
struct SaveErrorBanner: View {
    /// Room left above it (the workout sheet keeps its Timer / Pause / Finish row uncovered).
    var topInset: CGFloat = 8
    @State private var failures = SaveFailures.shared

    private func text(_ notice: SaveFailures.Notice) -> (title: String, detail: String) {
        switch notice {
        case .trying: ("Couldn't save your last change", "Trying again…")
        case .gaveUp: ("Not saved", "Keep the app open and tap Retry.")
        case .lostSet: ("A set from the lock screen wasn't saved", "Check your sets and tick it again.")
        case .lostRest: ("A change from the lock screen wasn't saved", "The time of a rest you skipped is missing.")
        }
    }

    var body: some View {
        if let notice = failures.notice {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text(notice).title)
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.text)
                    Text(text(notice).detail)
                        .appFont(13)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
                if notice == .gaveUp {
                    Button("Retry") { failures.retryNow() }
                        .appFont(15, .semibold)
                        .foregroundStyle(Theme.tabAccent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -10)
                        .accessibilityIdentifier("saveRetry")
                }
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
