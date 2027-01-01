import GymCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Settings > Data: backup, import and export, what is stored, and (last, alone) Delete all data.
struct DataSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session

    @State private var showImporter = false
    @State private var importProgress: Double?
    @State private var importResult: String?
    @State private var importFailed = false
    @State private var showExport = false
    @State private var counts = DataCounts()
    @State private var showDelete = false
    @State private var deleteText = ""
    @State private var deleted = false
    @State private var deleteError: String?
    @State private var deleting = false

    struct DataCounts { var workouts = 0, templates = 0, exercises = 0, measurements = 0 }

    private var isBusy: Bool { importProgress != nil || deleting }

    var body: some View {
        ScrollViewReader { proxy in
            SettingsPage("Data") {
                // One thing at a time: no restore, export or delete while an import (or a delete) runs.
                BackupSettingsCard().disabled(isBusy)
                SettingsCard("Import & export", footer: "Pick the workout CSV you exported from your old app. Workouts you already have are skipped.") {
                    importRow
                    Button { showExport = true } label: {
                        SettingsActionLabel("Export data", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("exportData")
                    .disabled(isBusy)
                }
                SettingsCard("Stored") {
                    countRow("Workouts", counts.workouts)
                    countRow("Templates", counts.templates)
                    countRow("Exercises", counts.exercises)
                    countRow("Measurements", counts.measurements)
                }
                deleteCard
                    .padding(.top, 8)
                    .id("data")
            }
            #if DEBUG
            .task {
                // `-gymlogScreen settingsData`: export, re-import that file (should add 0), then show the results.
                guard SettingsRoute.debugScreen == "settingsData" else { return }
                let url = FileManager.default.temporaryDirectory.appending(path: "settingsData.csv")
                do {
                    try StrongCSVExporter.export(context: ModelContext(context.container), weightUnit: .current).write(to: url, atomically: true, encoding: .utf8)
                } catch { importResult = "Export failed: \(error.localizedDescription)"; importFailed = true; return }
                runImport(url)
                while importProgress != nil { try? await Task.sleep(for: .milliseconds(200)) }
                withAnimation { proxy.scrollTo("data", anchor: .bottom) }
            }
            #endif
        }
        // Leaving in the middle would let a second import or delete start beside the first.
        .navigationBarBackButtonHidden(isBusy)
        .interactiveDismissDisabled(isBusy)
        .sheet(isPresented: $showExport) { ExportDataView() }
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
            Text("This removes \(Fmt.weight(Double(counts.workouts))) workouts, \(counts.templates) templates and \(counts.measurements) measurements. A backup of everything is saved first, so you can still restore it. Your name, photo and settings are kept. Type DELETE to confirm.")
        }
        .task { refreshCounts() }
    }

    // MARK: Rows

    @ViewBuilder private var importRow: some View {
        Button {
            importResult = nil
            showImporter = true
        } label: {
            SettingsActionLabel("Import Strong or Hevy CSV", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.pressable)
        .disabled(isBusy)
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
                .padding(.vertical, 8)
        }
    }

    private var deleteCard: some View {
        SettingsCard(footer: "A backup is saved first. Your name, photo and settings are kept.") {
            Button {
                deleteText = ""
                showDelete = true
            } label: {
                SettingsActionLabel(deleting ? "Saving a backup first…" : "Delete all data", systemImage: "trash.fill", color: Theme.danger, busy: deleting)
            }
            .disabled(isBusy)
            .buttonStyle(.pressable)
            if deleted {
                Label("All data deleted", systemImage: "checkmark.circle.fill").appFont(15).foregroundStyle(Theme.good)
            }
            if let deleteError {
                Label(deleteError, systemImage: "exclamationmark.triangle.fill").appFont(15).foregroundStyle(Theme.danger)
                    .padding(.vertical, 8)
            }
        }
    }

    private func countRow(_ title: String, _ n: Int) -> some View {
        SettingsValueLabel(title, value: Fmt.weight(Double(n)))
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
                let progress: @Sendable (Double) -> Void = { value in
                    Task { @MainActor in importProgress = max(importProgress ?? 0, value) }
                }
                let summary = HevyCSV.isHevy(text)
                    ? try await HevyCSV.importCSV(text, into: container, progress: progress)
                    : try await StrongCSVImporter.importCSV(text, into: container, weightUnit: .current, progress: progress)
                importResult = summary.text
                if summary.workouts > 0 { BackupCenter.shared.request() }
            } catch {
                importResult = error.localizedDescription
                importFailed = true
            }
            importProgress = nil
            refreshCounts()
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
            ProfileDashboardModel.shared.reset()
            BackupCenter.shared.request()
        } catch {
            deleteError = "Nothing was deleted: \(error.localizedDescription)"
        }
        refreshCounts()
    }
}
