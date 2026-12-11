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
}
#endif
