import GymCore
import SwiftData
import SwiftUI

/// The whole screen while a restore replaces the data.
struct RestoringView: View {
    let progress: Double

    var body: some View {
        VStack(spacing: 16) {
            Text("Restoring your workouts").appFont(22, .bold).foregroundStyle(Theme.text)
            ProgressView(value: progress).tint(Theme.accent).frame(maxWidth: 260)
            Text("Keep GymLog open").appFont(15).foregroundStyle(Theme.textDim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .accessibilityIdentifier("restoringView")
    }
}

/// "Couldn't back up" (at most once a day, until closed) and "Backup restored" (5 s), above the tab bar.
struct BackupBanner: View {
    @State private var center = BackupCenter.shared

    var body: some View {
        if let banner = center.banner {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: banner.isFailure ? "exclamationmark.icloud.fill" : "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(banner.isFailure ? Theme.warmup : Theme.good)
                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.title).appFont(15, .semibold).foregroundStyle(Theme.text)
                    Text(banner.detail).appFont(13).foregroundStyle(Theme.textDim).lineLimit(4)
                }
                Spacer(minLength: 0)
                CloseButton { center.dismissBanner() }
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("backupBanner")
            .task(id: banner) {
                // Good news leaves by itself; a failure stays until closed.
                guard !banner.isFailure else { return }
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { center.dismissBanner() }
            }
        }
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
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
}

/// Settings > Restore from Backup, and "Choose Another Backup" on first launch.
struct BackupListView: View {
    /// First launch: there is nothing to replace, so no confirmation.
    var confirms = true

    @Environment(\.modelContext) private var context
    @State private var center = BackupCenter.shared
    @State private var items: [BackupCenter.Item]?
    @State private var devices: [URL: String] = [:]
    @State private var picked: BackupCenter.Item?
    @State private var showConfirm = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error { SettingsNote(text: error, isFailure: true) { self.error = nil }.accessibilityIdentifier("restoreError") }
                if let items {
                    if items.isEmpty { empty }
                    section("iCloud", .cloud, items)
                    section("On this iPhone", .phone, items)
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(!BackupPlaces.buildHasCloud || center.cloudIsOn == false ? "Looking for backups…" : "Checking iCloud…").appFont(16).foregroundStyle(Theme.textDim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Restore")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(center.preparingID != nil)
        .task { await load() }
        .refreshable { await load() }
        .appPrompt(isPresented: $showConfirm, prompt)
    }

    private func load() async {
        let found = await center.items(patience: .seconds(5))
        items = found
        for item in found where devices[item.id] == nil {
            devices[item.id] = await BackupCenter.manifest(of: item)?.deviceName
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: BackupPlaces.buildHasCloud ? "icloud.slash" : "externaldrive").font(.system(size: 32)).foregroundStyle(Theme.textDim)
            Text("No backups yet").appFont(17, .semibold).foregroundStyle(Theme.text)
            Text(!BackupPlaces.buildHasCloud ? "GymLog makes one after each workout."
                 : center.cloudIsOn == true ? "They can take a minute to show up on a new iPhone. Pull down to check again."
                 : "iCloud is off, and there is no backup on this iPhone.")
                .appFont(15).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .cardStyle()
    }

    @ViewBuilder private func section(_ title: String, _ place: BackupCenter.Item.Place, _ all: [BackupCenter.Item]) -> some View {
        let rows = all.filter { $0.place == place }
        if !rows.isEmpty {
            SettingsCard(title) {
                ForEach(rows) { row($0) }
            }
        }
    }

    private func row(_ item: BackupCenter.Item) -> some View {
        Button {
            picked = item
            if confirms { showConfirm = true } else { restore(item) }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(item)).appFont(16).foregroundStyle(Theme.text)
                    Text([Self.workouts(item), devices[item.id]].compactMap { $0 }.joined(separator: " · "))
                        .appFont(13).foregroundStyle(Theme.textDim)
                }
                Spacer(minLength: 8)
                if center.preparingID == item.id {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.textFaint)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("backupRow")
    }

    private var prompt: AppPrompt? {
        guard let picked else { return nil }
        let now = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        return AppPrompt(title: "Replace everything?",
                         message: "Your \(now > 0 ? "\(Self.count(now)), " : "")templates and settings are replaced with the backup from \(Self.date(picked)) (\(Self.workouts(picked))). A backup of what you have now is saved first.",
                         actions: [.init(title: "Replace and Restore", role: .destructive, identifier: "confirmRestore") { restore(picked) },
                                   .init(title: "Cancel", role: .cancel)])
    }

    private func restore(_ item: BackupCenter.Item) {
        error = nil
        Task { error = await center.restore(item) }
    }

    /// "Before delete, Dec 22, 2026 at 2:30 PM" for the pinned ones.
    static func title(_ item: BackupCenter.Item) -> String {
        switch item.entry.name.kind {
        case .regular: date(item)
        case .beforeDelete: "Before delete, \(date(item))"
        case .beforeRestore: "Before restore, \(date(item))"
        case .beforeImport: "Before import, \(date(item))"
        }
    }
    static func date(_ item: BackupCenter.Item) -> String { item.entry.name.createdAt.formatted(date: .abbreviated, time: .shortened) }
    static func workouts(_ item: BackupCenter.Item) -> String { count(item.entry.name.workouts) }
    static func count(_ n: Int) -> String { "\(Fmt.weight(Double(n))) \(n == 1 ? "workout" : "workouts")" }
}

/// First launch: restore a backup (the default when there is one), or start empty (UI-test stores can also import the
/// bundled history).
struct FirstLaunchView: View {
    let importer: FirstLaunchImport
    let importHistory: () -> Void
    let startEmpty: () -> Void

    @Environment(\.modelContext) private var context
    @State private var center = BackupCenter.shared
    @State private var error: String?
    /// Which of the two offered backups is chosen (the newest at first).
    @State private var picksLargest = false

    var body: some View {
        NavigationStack {
            // Centred when it fits, scrolls at large text sizes.
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }.scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder private var content: some View {
        if importer.isChecking {
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text(BackupPlaces.buildHasCloud ? "Checking iCloud…" : "Looking for backups…").appFont(22, .bold).foregroundStyle(Theme.text)
                Text("Looking for a backup of your workouts.").appFont(15).foregroundStyle(Theme.textDim)
                Button("Don't Wait") { importer.stopChecking(container: context.container) }
                    .buttonStyle(.primary(.tint, fullWidth: false))
                    .padding(.top, 8)
                    .accessibilityIdentifier("firstRunDontWait")
            }
            .padding(32)
        } else if let offer = importer.offer {
            let best = picksLargest ? offer.largest ?? offer.newest : offer.newest
            VStack(spacing: 14) {
                icon("icloud.and.arrow.down", Theme.accent)
                title("Welcome back")
                if let largest = offer.largest {
                    Text("Your newest backup has far fewer workouts than an older one. Pick the one to restore.")
                        .appFont(15).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
                    choice("Newest", offer.newest, chosen: !picksLargest) { picksLargest = false }
                        .accessibilityIdentifier("firstRunNewest")
                    choice("Largest", largest, chosen: picksLargest) { picksLargest = true }
                        .accessibilityIdentifier("firstRunLargest")
                } else {
                    VStack(spacing: 4) {
                        Text(best.place == .cloud ? "iCloud backup" : "Backup on this iPhone").appFont(13).foregroundStyle(Theme.textDim)
                        Text(BackupListView.date(best)).appFont(17, .semibold).foregroundStyle(Theme.text)
                        Text(BackupListView.workouts(best)).appFont(15).foregroundStyle(Theme.textDim)
                    }
                    .frame(maxWidth: .infinity)
                    .cardStyle()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("firstRunBackup")
                }
                if let error { SettingsNote(text: error, isFailure: true) { self.error = nil } }
                Button {
                    error = nil
                    Task { error = await center.restore(best) }
                } label: {
                    if center.preparingID == nil { Text(best.place == .cloud ? "Restore from iCloud Backup" : "Restore Backup") } else { ProgressView().tint(Theme.onAccent) }
                }
                .buttonStyle(.primary(.accent))
                .accessibilityIdentifier("firstRunRestore")
                if importer.items.count > 1 {
                    NavigationLink("Choose Another Backup") { BackupListView(confirms: false) }
                        .buttonStyle(.primary(.tint))
                        .accessibilityIdentifier("firstRunOther")
                }
                if FirstLaunchImport.offersBundledHistory {
                    Button("Import Built-in History Instead", action: importHistory)
                        .buttonStyle(.primary(.tint))
                        .accessibilityIdentifier("firstRunImport")
                }
                emptyButton
            }
            .padding(24)
            .disabled(center.preparingID != nil)
        } else {
            VStack(spacing: 14) {
                icon(center.cloudIsOn == false ? "icloud.slash" : "icloud", Theme.textDim)
                title(noBackupTitle)
                Text(center.cloudIsOn == false
                     ? "To restore a backup, sign in to iCloud and turn on iCloud Drive in the Settings app, then check again."
                     : "If you had GymLog on another iPhone, its backup can take a minute to show up here.")
                    .appFont(15).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
                    .padding(.bottom, 8)
                if FirstLaunchImport.offersBundledHistory {
                    Button("Import Built-in History", action: importHistory)
                        .buttonStyle(.primary(.accent))
                        .accessibilityIdentifier("firstRunImport")
                }
                Button("Check Again") { importer.check(container: context.container) }
                    .buttonStyle(.primary(.tint))
                    .accessibilityIdentifier("firstRunCheckAgain")
                emptyButton
            }
            .padding(24)
        }
    }

    /// Only what is known: "Don't Wait" can come before iCloud has answered at all, or before it listed every file.
    private var noBackupTitle: String {
        switch center.cloudIsOn {
        case nil: "Still checking iCloud"
        case true?: importer.stoppedEarly ? "No backup found yet" : "No backup found"
        case false?: "iCloud is off"
        }
    }

    private func choice(_ label: String, _ item: BackupCenter.Item, chosen: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22)).foregroundStyle(chosen ? Theme.accent : Theme.textDim)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(label): \(BackupListView.workouts(item))").appFont(17, .semibold).foregroundStyle(Theme.text)
                    Text(BackupListView.title(item)).appFont(14).foregroundStyle(Theme.textDim).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .cardStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var emptyButton: some View {
        VStack(spacing: 4) {
            Button("Continue Without Importing", action: startEmpty)
                .appFont(17, .semibold)
                .foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.pressable)
                .accessibilityIdentifier("firstRunEmpty")
            Text("You can restore a backup later in Settings.").appFont(13).foregroundStyle(Theme.textDim)
        }
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 44, weight: .medium)).foregroundStyle(color).accessibilityHidden(true)
    }

    private func title(_ text: String) -> some View {
        Text(text).appFont(24, .bold).foregroundStyle(Theme.text).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
    }
}
