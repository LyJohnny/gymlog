import Foundation
import SwiftData

extension Notification.Name {
    /// Posted on the main thread when a save failed (`ModelContext.saveOrReport`). userInfo["message"]: the error text.
    public static let gymlogSaveFailed = Notification.Name("gymlogSaveFailed")
}

/// Failed saves must be seen: `assertionFailure` and `try?` say nothing in a release build.
public enum SaveReport {
    /// The newest failure's text (nil until one happens).
    nonisolated(unsafe) public private(set) static var lastFailure: String?

    static func report(_ error: Error) {
        let message = String(describing: error)
        lastFailure = message
        NSLog("[save] failed: \(message)")
        let post = { NotificationCenter.default.post(name: .gymlogSaveFailed, object: nil, userInfo: ["message": message]) }
        if Thread.isMainThread { post() } else { DispatchQueue.main.async(execute: post) }
    }
}

extension ModelContext {
    /// Saves; on failure logs and posts `.gymlogSaveFailed` (the app shows a banner that stays). The unsaved changes
    /// stay in the context, so the next save tries them again. True when it saved.
    @discardableResult
    public func saveOrReport() -> Bool {
        do {
            try save()
            return true
        } catch {
            SaveReport.report(error)
            return false
        }
    }
}
