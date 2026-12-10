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

    struct DataCounts { var workouts = 0, templates = 0, exercises = 0, measurements = 0 }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section("Workouts") {
                    Picker("Default rest", selection: $defaultRest) {
                        Text("Off").tag(0)
                        ForEach(Array(stride(from: 15, through: 300, by: 15)), id: \.self) { Text(Fmt.clock(Double($0))).tag($0) }
                    }
                    Stepper("Weekly goal: \(weeklyGoal) gym \(weeklyGoal == 1 ? "day" : "days")", value: $weeklyGoal, in: 1...7)
                    Toggle("Start templates with one tap", isOn: $oneTapStart)
                    Toggle("Always update template values", isOn: $alwaysUpdateTemplate)
                }
                .listRowBackground(Theme.card)
                Section("Rest timer") {
                    Toggle("Sound", isOn: $sound)
                    Toggle("Haptics", isOn: $haptics)
                }
                .listRowBackground(Theme.card)
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Video search: add channel name").font(.subheadline).foregroundStyle(Theme.textDim)
                        TextField("Channel name (optional)", text: $videoChannel)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.words)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Video search: add channel name")
                            .accessibilityIdentifier("videoChannelField")
                    }
                    .id("video")
                } header: { Text("Exercise videos") } footer: {
                    Text("Watch Video searches YouTube for the exercise name plus this channel. Leave it blank to search all of YouTube.")
                }
                .listRowBackground(Theme.card)
                Section {
                    HStack {
                        Text("Weight")
                        Spacer()
                        Text("lb").foregroundStyle(Theme.textDim)
                    }
                    HStack {
                        Text("kg")
                        Spacer()
                        Text("Coming later").font(.footnote)
                    }
                    .foregroundStyle(Theme.textDim)
                    .accessibilityElement(children: .combine)
                } header: { Text("Units") }
                .listRowBackground(Theme.card)
                Section {
                    importRow
                    exportRows
                } header: { Text("Import / export") } footer: {
                    Text("Import reads a Strong CSV export. Workouts you already have are skipped.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle("Apple Health (coming soon)", isOn: .constant(false)).disabled(true)
                } footer: { Text("Saving workouts to Apple Health is not set up yet.") }
                .listRowBackground(Theme.card)
                dataSection
                Section {
                    NavigationLink("Credits") { CreditsView() }
                } footer: { Text("Exercise drawings and how-tos: everkinetic (CC BY-SA 4.0) and free-exercise-db.") }
                .listRowBackground(Theme.card)
            }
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
            .scrollContentBackground(.hidden)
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
                Button("Delete everything", role: .destructive) { deleteAll() }
                    .disabled(deleteText != "DELETE")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes \(Fmt.weight(Double(counts.workouts))) workouts, \(counts.templates) templates and \(counts.measurements) measurements. It can't be undone. Type DELETE to confirm.")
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
            Label("Import Strong CSV", systemImage: "square.and.arrow.down")
        }
        .disabled(importProgress != nil)
        if let p = importProgress {
            VStack(alignment: .leading, spacing: 6) {
                Text("Importing… \(Int(p * 100))%").font(.subheadline).foregroundStyle(Theme.textDim).monospacedDigit()
                ProgressView(value: p).tint(Theme.accent)
            }
        }
        if let importResult {
            Label(importResult, systemImage: importFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(importFailed ? Theme.danger : Theme.good)
        }
    }

    @ViewBuilder private var exportRows: some View {
        if let exportURL {
            ShareLink(item: exportURL) {
                Label("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
            }
        } else {
            Button {
                runExport()
            } label: {
                HStack {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                    if exporting { Spacer(); ProgressView() }
                }
            }
            .disabled(exporting)
        }
        if let exportError {
            Label(exportError, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Theme.danger)
        }
    }

    private var dataSection: some View {
        Section {
            countRow("Workouts", counts.workouts)
            countRow("Templates", counts.templates)
            countRow("Exercises", counts.exercises)
            countRow("Measurements", counts.measurements)
            Button("Delete all data", role: .destructive) {
                deleteText = ""
                showDelete = true
            }
            .foregroundStyle(Theme.danger)
            if deleted {
                Label("All data deleted", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
            }
        } header: { Text("Data") }
        .listRowBackground(Theme.card)
        .id("data")
    }

    private func countRow(_ title: String, _ n: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(Fmt.weight(Double(n))).foregroundStyle(Theme.textDim).monospacedDigit()
        }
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
    private func deleteAll() {
        guard deleteText == "DELETE" else { return }
        if session.activeWorkout != nil { session.cancel() }
        do {
            try DataReset.deleteAll(context: context, photosDirectory: MediaLibrary.photosDirectory)
            deleted = true
            exportURL = nil
        } catch {
            exportError = "Delete failed: \(error.localizedDescription)"
        }
        refreshCounts()
    }
}
