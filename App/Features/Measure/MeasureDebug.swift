#if DEBUG
import GymCore
import SwiftData
import UIKit

/// DEBUG-only screenshot helpers. Never compiled into release builds.
enum MeasureDebug {
    /// `-gymlogSeedMeasurements YES`: adds sample entries once, if the store has none.
    static func seedIfRequested(context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "gymlogSeedMeasurements"),
              (try? context.fetchCount(FetchDescriptor<BodyMeasurement>())) == 0 else { return }
        let day: TimeInterval = 86400
        let now = Date()
        for (i, w) in [186.2, 185.0, 185.6, 184.1, 183.4, 182.8].enumerated() {
            context.insert(BodyMeasurement(kind: .bodyWeight, value: w, date: now.addingTimeInterval(-Double(5 - i) * 7 * day)))
        }
        for (i, f) in [19.5, 18.8, 18.2].enumerated() {
            context.insert(BodyMeasurement(kind: .bodyFat, value: f, date: now.addingTimeInterval(-Double(2 - i) * 14 * day)))
        }
        context.insert(BodyMeasurement(kind: .waist, value: 33.5, date: now.addingTimeInterval(-3 * day)))
        context.insert(BodyMeasurement(kind: .leftBicep, value: 14.25, date: now.addingTimeInterval(-3 * day)))
        try? context.save()
    }

    /// `-gymlogScreen profile|muscles|settings|measure|measureDetail|profile2...`: switches the tab bar to Profile
    /// (Body measurements now live there).
    static func selectTabIfRequested() {
        guard !didSelect, let screen = UserDefaults.standard.string(forKey: "gymlogScreen") else { return }
        let index: Int
        switch screen {
        case "profile", "muscles", "settings", "settingsData", "measure", "measureDetail", "profilePRs", "profileParts", "profileTop", "profileBottom", "settingsVideo": index = 0
        default: return
        }
        didSelect = true
        func attempt(_ tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let roots = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap(\.windows).compactMap(\.rootViewController)
                if let tabs = roots.lazy.compactMap(findTabs).first, tabs.tabs.count > index {
                    // Go through the delegate like a real tap so SwiftUI's selection binding follows.
                    let tab = tabs.tabs[index]
                    if tabs.delegate?.tabBarController?(tabs, shouldSelectTab: tab) ?? true {
                        let previous = tabs.selectedTab
                        tabs.selectedTab = tab
                        tabs.delegate?.tabBarController?(tabs, didSelectTab: tab, previousTab: previous)
                    }
                } else if tries > 0 {
                    attempt(tries - 1)
                }
            }
        }
        attempt(60)
    }

    private static var didSelect = false

    private static func findTabs(_ vc: UIViewController) -> UITabBarController? {
        if let t = vc as? UITabBarController { return t }
        for child in vc.children + [vc.presentedViewController].compactMap({ $0 }) {
            if let t = findTabs(child) { return t }
        }
        return nil
    }
}
#endif
