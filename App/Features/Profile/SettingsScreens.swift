import ActivityKit
import GymCore
import SwiftData
import SwiftUI
import UserNotifications
import WatchConnectivity
import WidgetKit

/// Settings > Personal: name, photo, body numbers.
struct PersonalSettingsView: View {
    @Query(filter: #Predicate<BodyMeasurement> { $0.kindRaw == "bodyWeight" || $0.kindRaw == "height" },
           sort: \BodyMeasurement.date, order: .reverse)
    private var entries: [BodyMeasurement]
    @AppStorage(ProfileIdentity.nameKey, store: GymStore.sharedDefaults) private var name = ""
    @AppStorage(AppSettings.Key.weightUnit, store: GymStore.sharedDefaults) private var weightUnit = WeightUnit.lb.rawValue
    @AppStorage(AppSettings.Key.heightUnit, store: GymStore.sharedDefaults) private var heightUnit = HeightUnit.ftin.rawValue
    @State private var editingProfile = false
    @State private var editingHeight = false

    var body: some View {
        let weight = entries.first { $0.kind == .bodyWeight }
        let height = entries.first { $0.kind == .height }
        SettingsPage("Personal") {
            SettingsCard("Profile", footer: "Your name and photo stay on this iPhone. They are not in backups, and Delete all data keeps them.") {
                Button { editingProfile = true } label: { SettingsLinkLabel("Name and photo", value: name.isEmpty ? "Add" : name) }
                    .buttonStyle(.pressable)
            }
            SettingsCard("Body") {
                Button { editingHeight = true } label: {
                    SettingsLinkLabel("Height", value: height.map { HeightUnit(rawValue: heightUnit)?.heightText($0.value) ?? BodyHeight.text($0.value) } ?? "Add")
                }
                .buttonStyle(.pressable)
                NavigationLink(value: MeasurementKind.bodyWeight) {
                    SettingsLinkLabel("Body weight", value: weight.map { MeasureFormat.value($0.value, .bodyWeight) } ?? "Add")
                }
                .buttonStyle(.pressable)
                NavigationLink { MeasureView() } label: { SettingsLinkLabel("Body measurements") }
                    .buttonStyle(.pressable)
            }
            SettingsCard("Units", footer: "Changes how numbers show and how you type them. What you logged stays the same.") {
                unitRow("Weight", selection: $weightUnit, options: [("lb", "lb"), ("kg", "kg")], id: "weightUnit")
                unitRow("Height and body", selection: $heightUnit, options: [("ft/in", "ftin"), ("cm", "cm")], id: "heightUnit")
            }
        }
        .sheet(isPresented: $editingProfile) { EditProfileSheet() }
        .sheet(isPresented: $editingHeight) { HeightSheet(current: height) }
        // Widgets and the watch show weights too.
        .onChange(of: weightUnit) { WidgetCenter.shared.reloadAllTimelines(); PhoneWatchBridge.shared.push() }
    }

    private func unitRow(_ title: String, selection: Binding<String>, options: [(String, String)], id: String) -> some View {
        AdaptiveRow {
            Text(title)
        } value: {
            Picker(title, selection: selection) {
                ForEach(options, id: \.1) { Text($0.0).tag($0.1) }
            }
            .pickerStyle(.segmented)
            .frame(width: 120)
            .accessibilityIdentifier(id)
        }
    }
}

/// Settings > Workouts: rest, goal, templates, timer feedback, exercise videos.
struct WorkoutSettingsView: View {
    private static let store = GymStore.sharedDefaults
    @AppStorage(AppSettings.Key.defaultRest, store: store) private var defaultRest = 120
    @AppStorage(AppSettings.Key.sound, store: store) private var sound = true
    @AppStorage(AppSettings.Key.haptics, store: store) private var haptics = true
    @AppStorage(AppSettings.Key.oneTapStart, store: store) private var oneTapStart = true
    @AppStorage(AppSettings.Key.alwaysUpdateTemplate, store: store) private var alwaysUpdateTemplate = true
    @AppStorage(AppSettings.Key.weeklyGoal, store: store) private var weeklyGoal = 3
    @AppStorage(ExerciseVideo.channelKey, store: store) private var videoChannel = ExerciseVideo.defaultChannel
    @State private var recordsOnWatch = false
    @State private var hasHealth = true
    @State private var healthRefused = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollViewReader { proxy in
            SettingsPage("Workouts") {
                SettingsCard {
                    AdaptiveRow {
                        Text("Default rest")
                    } value: {
                        Picker("Default rest", selection: $defaultRest) {
                            Text("Off").tag(0)
                            ForEach(Array(stride(from: 15, through: 300, by: 15)), id: \.self) { Text(Fmt.clock(Double($0))).tag($0) }
                        }
                        .labelsHidden()
                        .tint(Theme.textDim)
                        .padding(.horizontal, -12) // the menu's own inset
                    }
                    Stepper("Weekly goal: \(weeklyGoal) gym \(weeklyGoal == 1 ? "day" : "days")", value: $weeklyGoal, in: 1...7)
                    Toggle("Start templates with one tap", isOn: $oneTapStart)
                    Toggle("Always update template values", isOn: $alwaysUpdateTemplate)
                }
                SettingsCard("Rest timer") {
                    Toggle("Sound", isOn: $sound)
                    Toggle("Haptics", isOn: $haptics)
                }
                if hasHealth {
                    SettingsCard("Apple Health", footer: healthRefused
                        ? "Health access is off. Allow GymLog in the Health app: your picture > Apps > GymLog."
                        : "Starting a workout here opens GymLog on your watch, which saves a strength workout with heart rate to Apple Health. When off, it records only if you open GymLog on the watch.") {
                        Toggle("Record on Apple Watch", isOn: recordOnWatch)
                    }
                    .id("health")
                }
                SettingsCard("Exercise videos",
                             footer: "Watch Video searches YouTube for the exercise name plus this channel. Leave it blank to search all of YouTube.") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Video search: add channel name").rowSub()
                        TextField("Channel name (optional)", text: $videoChannel)
                            .appFont(17)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.words)
                            .frame(minHeight: 24)
                            .insetField()
                            .accessibilityLabel("Video search: add channel name")
                            .accessibilityIdentifier("videoChannelField")
                    }
                    .padding(.vertical, 14)
                }
                .id("video")
            }
            .scrollDismissesKeyboard(.interactively)
            // Also when he is back from the Health app with access changed.
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                let state = await WatchWorkoutLauncher.shared.switchState()
                hasHealth = state != nil
                recordsOnWatch = state ?? false
                if recordsOnWatch { healthRefused = false }
            }
            #if DEBUG
            .task {
                guard SettingsRoute.debugScreen == "settingsVideo" else { return }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation { proxy.scrollTo("video", anchor: .center) }
            }
            #endif
        }
    }

    private var recordOnWatch: Binding<Bool> {
        Binding { recordsOnWatch } set: { on in
            recordsOnWatch = on
            Task {
                let now = await WatchWorkoutLauncher.shared.setOn(on)
                recordsOnWatch = now
                healthRefused = on && !now
            }
        }
    }
}

/// Settings > Apple Watch & alerts: what iOS allows right now. Read only; the switches are in the iOS Settings app.
struct AlertSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var notifications: UNAuthorizationStatus?
    @State private var liveActivities = false
    @State private var watch: String?

    var body: some View {
        SettingsPage("Apple Watch & alerts") {
            if let watch {
                SettingsCard("Watch", footer: watch == "Not installed" ? "Install GymLog from the Watch app on this iPhone." : nil) {
                    SettingsValueLabel("GymLog app", value: watch)
                }
            }
            SettingsCard("Alerts", footer: "Notifications tell you when a rest is over. Live Activities show the timer on the Lock Screen.") {
                if let notifications {
                    SettingsValueLabel("Notifications", value: Self.text(notifications))
                }
                SettingsValueLabel("Live Activities", value: liveActivities ? "On" : "Off")
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    SettingsActionLabel("Open iOS Settings", systemImage: "gearshape.fill")
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("openIOSSettings")
            }
        }
        // Again on return from the iOS Settings app.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            liveActivities = ActivityAuthorizationInfo().areActivitiesEnabled
            watch = Self.watchText()
            notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }

    private static func text(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: "Not asked yet"
        case .denied: "Off"
        case .provisional: "Quiet"
        default: "On"
        }
    }

    /// nil when iOS can't say (no watch support, or the link is not up yet).
    private static func watchText() -> String? {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return nil }
        guard WCSession.default.isPaired else { return "No watch paired" }
        return WCSession.default.isWatchAppInstalled ? "Installed" : "Not installed"
    }
}

/// Settings > About: version, credits, where the data lives.
struct AboutSettingsView: View {
    var body: some View {
        SettingsPage("About") {
            SettingsCard(footer: "Exercise drawings and how-tos: everkinetic (CC BY-SA 4.0) and free-exercise-db.") {
                SettingsValueLabel("Version", value: AppVersion.text)
                NavigationLink { CreditsView() } label: { SettingsLinkLabel("Credits") }
                    .buttonStyle(.pressable)
            }
            VStack(alignment: .leading, spacing: Metric.labelGap) {
                GroupLabel("Your data").padding(.horizontal, 16)
                Text("Your data stays on this iPhone\(BackupPlaces.buildHasCloud ? " and in your iCloud" : ""). Exports are plain CSV files that open in any spreadsheet.")
                    .appFont(15).lineSpacing(3)
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
            }
        }
    }
}
