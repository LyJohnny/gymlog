import GymCore
import SwiftData
import SwiftUI

/// The screens Settings opens.
enum SettingsRoute: Hashable {
    case personal, workouts, data, alerts, about

    #if DEBUG
    /// `-gymlogScreen settings...`: `settings` is the list, the rest open one of its screens.
    static var debugScreen: String? {
        UserDefaults.standard.string(forKey: "gymlogScreen").flatMap { $0.hasPrefix("settings") ? $0 : nil }
    }

    static var debugPath: [SettingsRoute] {
        switch debugScreen {
        case "settingsPersonal": [.personal]
        case "settingsWorkouts", "settingsVideo": [.workouts]
        case "settingsData", "settingsDataTop": [.data]
        case "settingsAlerts": [.alerts]
        case "settingsAbout": [.about]
        default: []
        }
    }
    #endif
}

/// The gear on Profile: who you are, whether your data is safe, then a short list of screens.
struct ProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var path = NavigationPath()
    @State private var caption: String?

    var body: some View {
        NavigationStack(path: $path) {
            SettingsPage("Account") {
                VStack(spacing: 12) {
                    ProfileCard(caption: caption)
                    BackupStatusRow()
                }
                SettingsCard("Settings") {
                    row("Personal", "person.fill", .personal)
                    row("Workouts", "dumbbell.fill", .workouts)
                    row("Data", "externaldrive.fill", .data)
                    row("Apple Watch & alerts", "applewatch", .alerts)
                    row("About", "info.circle.fill", .about)
                }
                Text("GymLog \(AppVersion.text)")
                    .captionText()
                    .frame(maxWidth: .infinity)
            }
            .toolbar { SheetCloseItem { dismiss() } }
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .personal: PersonalSettingsView()
                case .workouts: WorkoutSettingsView()
                case .data: DataSettingsView()
                case .alerts: AlertSettingsView()
                case .about: AboutSettingsView()
                }
            }
            .navigationDestination(for: MeasurementKind.self) { MeasureDetailView(kind: $0) }
            // Also on the way back from Data, where the count can change.
            .onAppear(perform: refreshCaption)
        }
        .presentationBackground(Theme.bg)
        #if DEBUG
        .onAppear { for route in SettingsRoute.debugPath { path.append(route) } }
        #endif
    }

    private func row(_ title: String, _ icon: String, _ route: SettingsRoute) -> some View {
        NavigationLink(value: route) { SettingsLinkLabel(title, systemImage: icon, height: Metric.hubRowHeight) }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("settings-\(title)")
    }

    /// "1,349 workouts · since Mar 2019"
    private func refreshCaption() {
        let finished = #Predicate<Workout> { $0.endedAt != nil }
        let count = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: finished))) ?? 0
        var first = FetchDescriptor<Workout>(predicate: finished, sortBy: [SortDescriptor(\.startedAt)])
        first.fetchLimit = 1
        guard count > 0, let start = try? context.fetch(first).first?.startedAt else { caption = "No workouts yet"; return }
        caption = "\(Fmt.weight(Double(count))) \(count == 1 ? "workout" : "workouts") · since \(HistoryFmt.monthShort(start))"
    }
}

enum AppVersion {
    /// "1.0 (7)"
    static var text: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}
