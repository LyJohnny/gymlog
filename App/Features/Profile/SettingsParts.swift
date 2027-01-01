import GymCore
import SwiftUI

/// A Settings screen: large title, groups 32 pt apart.
struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metric.groupGap, content: content)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 12)
                .padding(.bottom, 40)
        }
        .screenBackground()
        .navigationTitle(title)
        // A large title cannot wrap: "Apple Watch & alerts" would be cut off at accessibility text sizes.
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
    }
}

/// One Settings group: small label, card, footer. 56 pt rows with no lines between them.
struct SettingsCard<Content: View>: View {
    let title: String?
    let footer: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title { GroupLabel(title).padding(.horizontal, 16).padding(.bottom, Metric.labelGap) }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content()) { rows in
                    ForEach(rows) { row in
                        row.frame(maxWidth: .infinity, minHeight: Metric.rowHeight, alignment: .leading)
                            // Wrapped rows need air between them; one-line rows get it from their height.
                            .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
                    }
                }
            }
            .rowTitle()
            .foregroundStyle(Theme.text)
            .padding(.vertical, 4)
            .padding(.horizontal, 16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            if let footer { Text(footer).captionText().padding(.horizontal, 16).padding(.top, 8) }
        }
    }
}

/// The solid one-colour symbol in front of a row.
struct RowIcon: View {
    let systemImage: String
    var body: some View {
        Image(systemName: systemImage).font(.system(size: 20, weight: .semibold)).frame(width: 28).accessibilityHidden(true)
    }
}

/// Icon + words that do something, the whole row tappable. Red when it deletes.
struct SettingsActionLabel: View {
    let title: String
    let systemImage: String
    var color = Theme.text
    var busy = false

    init(_ title: String, systemImage: String, color: Color = Theme.text, busy: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
        self.busy = busy
    }

    var body: some View {
        HStack(spacing: 14) {
            RowIcon(systemImage: systemImage)
            Text(title).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if busy { ProgressView() }
        }
        .rowTitle()
        .foregroundStyle(color)
        .frame(minHeight: Metric.rowHeight)
        .contentShape(Rectangle())
    }
}

/// A row that opens another screen: optional icon in front, optional value before the arrow.
struct SettingsLinkLabel: View {
    let title: String
    var systemImage: String?
    var value: String?
    var height = Metric.rowHeight

    init(_ title: String, systemImage: String? = nil, value: String? = nil, height: CGFloat = Metric.rowHeight) {
        self.height = height
        self.title = title
        self.systemImage = systemImage
        self.value = value
    }

    var body: some View {
        HStack(spacing: 14) {
            if let systemImage { RowIcon(systemImage: systemImage) }
            AdaptiveRow {
                Text(title)
            } value: {
                if let value { Text(value).rowValue() }
            }
            RowChevron()
        }
        .rowTitle()
        .foregroundStyle(Theme.text)
        .frame(minHeight: height)
        .contentShape(Rectangle())
    }
}

/// A fact: label and value, nothing to tap.
struct SettingsValueLabel: View {
    let title: String
    let value: String
    init(_ title: String, value: String) { self.title = title; self.value = value }

    var body: some View {
        AdaptiveRow { Text(title) } value: { Text(value).rowValue() }
            .accessibilityElement(children: .combine)
    }
}

/// Label left, value right; the value goes under the label at accessibility text sizes or when both don't fit.
struct AdaptiveRow<Label: View, Value: View>: View {
    @ViewBuilder let label: () -> Label
    @ViewBuilder let value: () -> Value
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) { label(); value() }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 12) {
                label().multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                value().multilineTextAlignment(.trailing)
            }
        }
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
                HStack(spacing: 14) {
                    RowIcon(systemImage: center.cloudIsOn == false ? "icloud.slash.fill" : "icloud.fill")
                        .foregroundStyle(center.cloudIsOn == false ? Theme.warmup : Theme.text)
                    AdaptiveRow { Text("iCloud") } value: { Text(cloudText).rowValue() }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("backupCloud")
            } else {
                HStack(spacing: 14) {
                    RowIcon(systemImage: "iphone")
                    Text("On this iPhone only")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("backupLocalOnly")
            }
            HStack(spacing: 14) {
                RowIcon(systemImage: "clock.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last backup")
                    Text(center.lastBackupText).rowSub()
                }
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
            NavigationLink { BackupListView() } label: { SettingsLinkLabel("Restore from Backup…", systemImage: "clock.arrow.circlepath") }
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

    private var footer: String {
        !BackupPlaces.buildHasCloud
            ? "Everything in GymLog is backed up after each workout, on this iPhone. Deleting the app also deletes its backups."
            : center.cloudIsOn == false
            ? "iCloud is off, so backups stay on this iPhone and are lost with it. Sign in to iCloud and turn on iCloud Drive in the Settings app."
            : "Everything in GymLog is backed up after each workout. Files app: iCloud Drive, GymLog."
    }
}

extension BackupCenter {
    /// "Dec 25, 2026 at 9:41 PM · 1.2 MB · in iCloud"
    var lastBackupText: String {
        guard let last = status.lastSuccess else { return "None yet" }
        let place = !last.inCloud ? "on this iPhone only" : isUploaded == false ? "waiting to upload" : "in iCloud"
        return "\(last.date.formatted(date: .abbreviated, time: .shortened)) · \(last.bytes.formatted(.byteCount(style: .file))) · \(place)"
    }
}

/// Under the profile card: is my data safe? Opens Data.
struct BackupStatusRow: View {
    @State private var center = BackupCenter.shared

    var body: some View {
        let failed = center.status.failure != nil, none = center.status.lastSuccess == nil
        let warns = failed || none
        let cloud = BackupPlaces.buildHasCloud
        NavigationLink(value: SettingsRoute.data) {
            HStack(spacing: 14) {
                Image(systemName: cloud ? (failed ? "exclamationmark.icloud.fill" : "icloud.fill") : "iphone")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(warns ? AnyShapeStyle(Theme.warmup) : AnyShapeStyle(Theme.tabAccent))
                    .frame(width: 44, height: 44)
                    .background(warns ? AnyShapeStyle(Theme.field) : AnyShapeStyle(Theme.accentTint), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(failed ? "Backup failed" : none ? "No backup yet" : "Backed up").rowTitle().foregroundStyle(Theme.text)
                    Text(none ? "Made after each workout" : center.lastBackupText).rowSub()
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                RowChevron()
            }
            .frame(minHeight: 48)
            .cardStyle(padding: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("backupStatus")
        .task { await center.refreshCloudState() }
    }
}
