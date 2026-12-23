import GymCore
import SwiftUI

/// One Settings group as an app card: title inside the card like Profile's, 48 pt rows, hairlines between them.
struct SettingsCard<Content: View>: View {
    let title: String?
    let footer: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                if let title {
                    Text(title).appFont(17, .semibold).foregroundStyle(Theme.text)
                        .padding(.top, 14).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                Group(subviews: content()) { rows in
                    ForEach(rows) { row in
                        row.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        if row.id != rows.last?.id { Divider().overlay(Theme.cardBorder) }
                    }
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            if let footer {
                Text(footer).appFont(13).foregroundStyle(Theme.textDim).padding(.horizontal, 16)
            }
        }
    }
}

/// Icon + blue (or red) words, the whole row tappable.
struct SettingsActionLabel: View {
    let title: String
    let systemImage: String
    var color = Theme.accent
    var busy = false

    init(_ title: String, systemImage: String, color: Color = Theme.accent, busy: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
        self.busy = busy
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).frame(width: 24)
            Text(title).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if busy { ProgressView() }
        }
        .foregroundStyle(color)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// A row that opens another screen.
struct SettingsLinkLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.textFaint)
        }
        .foregroundStyle(Theme.text)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// A quiet note with a close button.
struct SettingsNote: View {
    let text: String
    let isFailure: Bool
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isFailure ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(isFailure ? Theme.warmup : Theme.textDim)
            Text(text).appFont(14).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            CloseButton(action: dismiss)
        }
        .insetField(padding: 12)
        .accessibilityElement(children: .contain)
    }
}

/// Settings > Backup: where backups go, the last one, Back Up Now, Restore.
struct BackupSettingsCard: View {
    @State private var center = BackupCenter.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsCard("Backup", footer: footer) {
            if BackupPlaces.buildHasCloud {
                HStack(spacing: 10) {
                    Image(systemName: center.cloudIsOn == false ? "icloud.slash" : "icloud.fill")
                        .foregroundStyle(center.cloudIsOn == false ? Theme.warmup : Theme.accent)
                        .frame(width: 24)
                    Text("iCloud")
                    Spacer()
                    Text(cloudText).foregroundStyle(Theme.textDim)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("backupCloud")
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "iphone").foregroundStyle(Theme.accent).frame(width: 24)
                    Text("On this iPhone only")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("backupLocalOnly")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Last backup")
                Text(lastText).appFont(14).foregroundStyle(Theme.textDim)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("backupLast")
            if let failure = center.status.failure {
                SettingsNote(text: Self.text(failure), isFailure: true) {
                    center.dismissFailure()
                }
                .padding(.vertical, 8)
                .accessibilityIdentifier("backupFailure")
            }
            Button { center.backUpNow() } label: {
                SettingsActionLabel(center.isBackingUp ? "Backing Up…" : "Back Up Now", systemImage: BackupPlaces.buildHasCloud ? "arrow.clockwise.icloud" : "arrow.clockwise", busy: center.isBackingUp)
            }
            .buttonStyle(.pressable)
            .disabled(center.isBackingUp)
            .accessibilityIdentifier("backUpNow")
            NavigationLink { BackupListView() } label: { SettingsLinkLabel("Restore from Backup…") }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("restoreFromBackup")
        }
        // Again on return from the Settings app, where iCloud Drive is switched on.
        .task(id: scenePhase) { if scenePhase == .active { await center.refreshCloudState() } }
    }

    private static func text(_ failure: BackupStatus.Failure) -> String {
        let when = failure.date.formatted(date: .abbreviated, time: .shortened)
        return failure.savedOnPhone
            ? "The iCloud backup on \(when) failed, so it was saved on this iPhone only. \(failure.message)"
            : "The backup on \(when) failed: \(failure.message)"
    }

    private var cloudText: String {
        switch center.cloudIsOn {
        case nil: "Checking…"
        case true?: "On"
        case false?: "Off"
        }
    }

    private var lastText: String {
        guard let last = center.status.lastSuccess else { return "None yet" }
        let place = !last.inCloud ? "on this iPhone only" : center.isUploaded == false ? "waiting to upload" : "in iCloud"
        return "\(last.date.formatted(date: .abbreviated, time: .shortened)) · \(last.bytes.formatted(.byteCount(style: .file))) · \(place)"
    }

    private var footer: String {
        !BackupPlaces.buildHasCloud
            ? "Everything in GymLog is backed up after each workout, on this iPhone. Deleting the app also deletes its backups."
            : center.cloudIsOn == false
            ? "iCloud is off, so backups stay on this iPhone and are lost with it. Sign in to iCloud and turn on iCloud Drive in the Settings app."
            : "Everything in GymLog is backed up after each workout. Files app: iCloud Drive, GymLog."
    }
}
