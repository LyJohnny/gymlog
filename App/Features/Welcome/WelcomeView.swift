import GymCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Shown once after a new install starts empty (`FirstLaunchImport.showsWelcome`): weight unit, weekly goal, then
/// start empty or import a Strong CSV. "Skip" on every step keeps the defaults; everything is in Settings later.
struct WelcomeView: View {
    let done: () -> Void

    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.Key.weightUnit, store: GymStore.sharedDefaults) private var weightUnit = "lb"
    @AppStorage(AppSettings.Key.weeklyGoal, store: GymStore.sharedDefaults) private var weeklyGoal = 3
    @State private var step = 0
    /// Picked on the first step; stored when leaving it (pounds unless the phone uses metric).
    @State private var unit = Locale.current.measurementSystem == .us ? "lb" : "kg"
    @State private var showImporter = false
    @State private var importProgress: Double?
    @State private var importResult: String?
    @State private var importFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Step \(step + 1) of 3").appFont(15, .medium).foregroundStyle(Theme.textDim)
                Spacer()
                if (importProgress == nil && importResult == nil) || importFailed {
                    Button("Skip", action: done)
                        .appFont(17, .semibold).foregroundStyle(Theme.tabAccent)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("welcomeSkip")
                }
            }
            .padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case 0: unitStep
                    case 1: goalStep
                    default: startStep
                    }
                }
                .padding(.top, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .screenBackground()
        .animation(.snappy(duration: 0.25), value: step)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            switch result {
            case .success(let url): runImport(url)
            case .failure(let error): importResult = error.localizedDescription; importFailed = true
            }
        }
    }

    // MARK: Steps

    private var unitStep: some View {
        Group {
            title("Welcome to GymLog")
            Text("Log your sets fast and see how you're getting stronger. Two quick questions first.")
                .appFont(17).foregroundStyle(Theme.textDim)
            Text("Show weights in").appFont(17, .semibold).foregroundStyle(Theme.text).padding(.top, 16)
            Picker("Show weights in", selection: $unit) {
                Text("Pounds (lb)").tag("lb")
                Text("Kilograms (kg)").tag("kg")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("welcomeUnit")
        }
    }

    private var goalStep: some View {
        Group {
            title("How many days a week?")
            Text("Your weekly goal. GymLog counts your gym days against it.")
                .appFont(17).foregroundStyle(Theme.textDim)
            HStack(spacing: 8) {
                ForEach(1...7, id: \.self) { n in
                    Button { weeklyGoal = n } label: {
                        Text("\(n)").appFont(20, .semibold, mono: true)
                            .foregroundStyle(weeklyGoal == n ? Theme.onAccent : Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(weeklyGoal == n ? AnyShapeStyle(Theme.tabAccent) : AnyShapeStyle(Theme.card), in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(n) \(n == 1 ? "day" : "days") a week")
                    .accessibilityAddTraits(weeklyGoal == n ? .isSelected : [])
                    .accessibilityIdentifier("welcomeGoal-\(n)")
                }
            }
            .padding(.top, 16)
            Text("You can change this any time in Settings.").appFont(15).foregroundStyle(Theme.textDim)
        }
    }

    private var startStep: some View {
        Group {
            title("Bring your workouts?")
            Text("Coming from Strong or Hevy? Export your workouts there as a CSV file and import it here. Or start empty.")
                .appFont(17).foregroundStyle(Theme.textDim)
            if let p = importProgress {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Importing… \(Int(p * 100))%").appFont(15).foregroundStyle(Theme.textDim).monospacedDigit()
                    ProgressView(value: p).tint(Theme.tabAccent)
                }
                .padding(.top, 8)
            }
            if let importResult {
                Label(importResult, systemImage: importFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .appFont(15)
                    .foregroundStyle(importFailed ? Theme.danger : Theme.good)
                    .padding(.top, 8)
                    .accessibilityIdentifier("welcomeImportResult")
            }
        }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        VStack(spacing: 12) {
            switch step {
            case 0:
                Button("Next") { weightUnit = unit; step = 1 }
                    .buttonStyle(.primary(.accent))
                    .accessibilityIdentifier("welcomeNext")
            case 1:
                Button("Next") { step = 2 }
                    .buttonStyle(.primary(.accent))
                    .accessibilityIdentifier("welcomeNext")
            default:
                if importResult != nil && !importFailed {
                    Button("Start using GymLog", action: done)
                        .buttonStyle(.primary(.accent))
                        .accessibilityIdentifier("welcomeDone")
                } else {
                    Button("Start empty", action: done)
                        .buttonStyle(.primary(.accent))
                        .accessibilityIdentifier("welcomeStartEmpty")
                    Button("Import a CSV file") { importResult = nil; showImporter = true }
                        .buttonStyle(.primary(.tint))
                        .accessibilityIdentifier("welcomeImport")
                }
            }
        }
        .disabled(importProgress != nil)
    }

    private func title(_ text: String) -> some View {
        Text(text).appFont(30, .bold).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
    }

    /// Same import as Settings > Data (Strong or Hevy CSV, idempotent).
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
        }
    }
}
