import GymCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session

    private static let store = GymStore.sharedDefaults
    @AppStorage(AppSettings.Key.defaultRest, store: store) private var defaultRest = 120
    @AppStorage(AppSettings.Key.sound, store: store) private var sound = true
    @AppStorage(AppSettings.Key.haptics, store: store) private var haptics = true
    @AppStorage(AppSettings.Key.oneTapStart, store: store) private var oneTapStart = true
    @AppStorage(AppSettings.Key.alwaysUpdateTemplate, store: store) private var alwaysUpdateTemplate = true
    @AppStorage(AppSettings.Key.weeklyGoal, store: store) private var weeklyGoal = 3
    @AppStorage(ExerciseVideo.channelKey, store: store) private var videoChannel = ExerciseVideo.defaultChannel

    @State private var showImporter = false
    @State private var importProgress: Double?
    @State private var importResult: String?
    @State private var importFailed = false
    @State private var exporting = false
    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var counts = DataCounts()
    @State private var showDelete = false
    @State private var deleteText = ""
    @State private var deleted = false
    @State private var deleteError: String?
    @State private var deleting = false

    struct DataCounts { var workouts = 0, templates = 0, exercises = 0, measurements = 0 }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SettingsCard("Workouts") {
                        HStack {
                            Text("Default rest")
                            Spacer()
                            Picker("Default rest", selection: $defaultRest) {
                                Text("Off").tag(0)
                                ForEach(Array(stride(from: 15, through: 300, by: 15)), id: \.self) { Text(Fmt.clock(Double($0))).tag($0) }
                            }
                            .labelsHidden()
                            .padding(.trailing, -12) // the menu's own inset
                        }
                        Stepper("Weekly goal: \(weeklyGoal) gym \(weeklyGoal == 1 ? "day" : "days")", value: $weeklyGoal, in: 1...7)
                        Toggle("Start templates with one tap", isOn: $oneTapStart)
                        Toggle("Always update template values", isOn: $alwaysUpdateTemplate)
                    }
                    SettingsCard("Rest timer") {
                        Toggle("Sound", isOn: $sound)
                        Toggle("Haptics", isOn: $haptics)
                    }
                    BackupSettingsCard()
                    SettingsCard("Exercise videos",
                                 footer: "Watch Video searches YouTube for the exercise name plus this channel. Leave it blank to search all of YouTube.") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Video search: add channel name").appFont(13).foregroundStyle(Theme.textDim)
                            TextField("Channel name (optional)", text: $videoChannel)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.words)
                                .frame(minHeight: 24)
                                .insetField()
                                .accessibilityLabel("Video search: add channel name")
                                .accessibilityIdentifier("videoChannelField")
                        }
                        .padding(.vertical, 8)
                    }
                    .id("video")
                    SettingsCard("Import / export", footer: "Import reads a Strong CSV export. Workouts you already have are skipped.") {
                        importRow
                        exportRows
                        NavigationLink { ExportDataView() } label: { SettingsLinkLabel("Export data") }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("exportData")
                    }
                    dataSection
                    SettingsCard(footer: "Exercise drawings and how-tos: everkinetic (CC BY-SA 4.0) and free-exercise-db.") {
                        NavigationLink { CreditsView() } label: { SettingsLinkLabel("Credits") }
                            .buttonStyle(.pressable)
                    }
                }
                .appFont(16)
                .foregroundStyle(Theme.text)
                .padding(Theme.margin)
            }
            .scrollDismissesKeyboard(.interactively)
            #if DEBUG
            .task {
                guard UserDefaults.standard.string(forKey: "gymlogScreen") == "settingsVideo" else { return }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation { proxy.scrollTo("video", anchor: .center) }
            }
            .task {
                // `-gymlogScreen settingsData`: export, re-import that file (should add 0), then show the results.
                guard UserDefaults.standard.string(forKey: "gymlogScreen") == "settingsData" else { return }
                runExport()
                while exporting { try? await Task.sleep(for: .milliseconds(200)) }
                if let exportURL { runImport(exportURL) }
                while importProgress != nil { try? await Task.sleep(for: .milliseconds(200)) }
                withAnimation { proxy.scrollTo("data", anchor: .bottom) }
            }
            #endif
            }
            .background(Theme.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
                switch result {
                case .success(let url): runImport(url)
                case .failure(let error): importResult = error.localizedDescription; importFailed = true
                }
            }
            .alert("Delete all data?", isPresented: $showDelete) {
                TextField("Type DELETE", text: $deleteText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Delete everything", role: .destructive) { Task { await deleteAll() } }
                    .disabled(deleteText != "DELETE")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes \(Fmt.weight(Double(counts.workouts))) workouts, \(counts.templates) templates and \(counts.measurements) measurements. A backup of everything is saved first, so you can still restore it. Type DELETE to confirm.")
            }
            .task { refreshCounts() }
        }
        .presentationBackground(Theme.bg)
    }

    // MARK: Rows

    @ViewBuilder private var importRow: some View {
        Button {
            importResult = nil
            showImporter = true
        } label: {
            SettingsActionLabel("Import Strong CSV", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.pressable)
        .disabled(importProgress != nil)
        if let p = importProgress {
            VStack(alignment: .leading, spacing: 6) {
                Text("Importing… \(Int(p * 100))%").appFont(15).foregroundStyle(Theme.textDim).monospacedDigit()
                ProgressView(value: p).tint(Theme.accent)
            }
        }
        if let importResult {
            Label(importResult, systemImage: importFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .appFont(15)
                .foregroundStyle(importFailed ? Theme.danger : Theme.good)
        }
    }

    @ViewBuilder private var exportRows: some View {
        if let exportURL {
            ShareLink(item: exportURL) {
                SettingsActionLabel("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pressable)
        } else {
            Button {
                runExport()
            } label: {
                SettingsActionLabel("Export CSV", systemImage: "square.and.arrow.up", busy: exporting)
            }
            .buttonStyle(.pressable)
            .disabled(exporting)
        }
        if let exportError {
            Label(exportError, systemImage: "exclamationmark.triangle.fill").appFont(15).foregroundStyle(Theme.danger)
        }
    }

    private var dataSection: some View {
        SettingsCard("Data") {
            countRow("Workouts", counts.workouts)
            countRow("Templates", counts.templates)
            countRow("Exercises", counts.exercises)
            countRow("Measurements", counts.measurements)
            Button {
                deleteText = ""
                showDelete = true
            } label: {
                SettingsActionLabel(deleting ? "Saving a backup first…" : "Delete all data", systemImage: "trash", color: Theme.danger, busy: deleting)
            }
            .disabled(deleting)
            .buttonStyle(.pressable)
            if deleted {
                Label("All data deleted", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
            }
            if let deleteError {
                Label(deleteError, systemImage: "exclamationmark.triangle.fill").appFont(15).foregroundStyle(Theme.danger)
            }
        }
        .id("data")
    }

    private func countRow(_ title: String, _ n: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(Fmt.weight(Double(n))).foregroundStyle(Theme.textDim).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dataCount-\(title)")
    }

    // MARK: Actions

    private func refreshCounts() {
        counts = DataCounts(
            workouts: (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0,
            templates: (try? context.fetchCount(FetchDescriptor<WorkoutTemplate>())) ?? 0,
            exercises: (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0,
            measurements: (try? context.fetchCount(FetchDescriptor<BodyMeasurement>())) ?? 0)
    }

    private func runImport(_ url: URL) {
        importProgress = 0
        importFailed = false
        let container = context.container
        Task {
            do {
                let text = try await Task.detached {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try String(contentsOf: url, encoding: .utf8)
                }.value
                let summary = try await StrongCSVImporter.importCSV(text, into: container) { value in
                    Task { @MainActor in importProgress = max(importProgress ?? 0, value) }
                }
                importResult = "Added \(Fmt.weight(Double(summary.workouts))) \(summary.workouts == 1 ? "workout" : "workouts"), skipped \(Fmt.weight(Double(summary.skipped))) already imported"
                    + (summary.skippedRows > 0 ? ", ignored \(Fmt.weight(Double(summary.skippedRows))) unreadable \(summary.skippedRows == 1 ? "row" : "rows")" : "")
                if summary.workouts > 0 { BackupCenter.shared.request() }
            } catch {
                importResult = error.localizedDescription
                importFailed = true
            }
            importProgress = nil
            exportURL = nil
            refreshCounts()
        }
    }

    private func runExport() {
        exporting = true
        exportError = nil
        let container = context.container
        Task {
            do {
                exportURL = try await Task.detached(priority: .userInitiated) {
                    let csv = try StrongCSVExporter.export(context: ModelContext(container))
                    let day = Date().formatted(.iso8601.year().month().day())
                    let url = FileManager.default.temporaryDirectory.appending(path: "GymLog export \(day).csv")
                    try csv.write(to: url, atomically: true, encoding: .utf8)
                    return url
                }.value
            } catch {
                exportError = "Export failed: \(error.localizedDescription)"
            }
            exporting = false
        }
    }

    /// Deletes every workout, template, exercise, measurement and exercise photo, then restores the built-in exercise list.
    /// A pinned backup is saved first; without it nothing is deleted.
    private func deleteAll() async {
        guard deleteText == "DELETE", !deleting else { return }
        deleting = true
        defer { deleting = false }
        deleted = false
        if let problem = await BackupCenter.shared.backUpBeforeDelete() {
            deleteError = "Nothing was deleted, because the backup before it failed: \(problem)"
            return
        }
        if session.activeWorkout != nil { session.cancel() }
        deleteError = nil
        do {
            try DataReset.deleteAll(context: context, photosDirectory: MediaLibrary.photosDirectory)
            deleted = true
            exportURL = nil
            ProfileDashboardModel.shared.reset()
            BackupCenter.shared.request()
        } catch {
            deleteError = "Nothing was deleted: \(error.localizedDescription)"
        }
        refreshCounts()
    }
}
