import Foundation
import SwiftData

extension Notification.Name {
    /// Posted on the main thread when a save failed (`ModelContext.saveOrReport`). object: the context, userInfo["message"]:
    /// the error text.
    public static let gymlogSaveFailed = Notification.Name("gymlogSaveFailed")
}

/// Failed saves must be seen: `assertionFailure` and `try?` say nothing in a release build.
public enum SaveReport {
    /// The newest failure's text (nil until one happens).
    nonisolated(unsafe) public private(set) static var lastFailure: String?

    /// `context`: the one whose changes are still waiting (the notification's object).
    public static func report(_ error: Error, in context: ModelContext?) {
        let message = String(describing: error)
        lastFailure = message
        NSLog("[save] failed: \(message)")
        let post = { NotificationCenter.default.post(name: .gymlogSaveFailed, object: context, userInfo: ["message": message]) }
        if Thread.isMainThread { post() } else { DispatchQueue.main.async(execute: post) }
    }
}

extension ModelContext {
    /// Saves; on failure logs and posts `.gymlogSaveFailed` (the app shows a banner and tries again, `SaveRetry`). The
    /// unsaved changes stay in the context, so any later save writes them. True when it saved.
    @discardableResult
    public func saveOrReport() -> Bool {
        do {
            try save()
            return true
        } catch {
            SaveReport.report(error, in: self)
            return false
        }
    }
}

/// Trying a failed save again: every 5 s, at most 12 times, then only when he taps Retry (or a later change or leaving the
/// app saves). A value type without a clock, so every way it ends can be tested; `SaveFailures` in the app runs it.
public struct SaveRetry: Equatable, Sendable {
    public static let interval: TimeInterval = 5
    public static let maxTries = 12

    public enum Phase: Equatable, Sendable { case idle, trying, gaveUp }
    public private(set) var phase = Phase.idle
    public private(set) var tries = 0

    public init() {}

    /// A save failed. True: start the loop (none is running). One that gave up stays so.
    public mutating func saveFailed() -> Bool {
        guard phase == .idle else { return false }
        phase = .trying
        return true
    }

    /// He tapped Retry. True: start the loop.
    public mutating func retryTapped() -> Bool {
        guard phase == .gaveUp else { return false }
        phase = .trying
        tries = 0
        return true
    }

    /// The loop tried once. True: try again in `interval`.
    public mutating func tried(saved: Bool) -> Bool {
        guard phase == .trying else { return false }
        if saved { stop(); return false }
        tries += 1
        if tries >= Self.maxTries { phase = .gaveUp }
        return phase == .trying
    }

    /// The changes are on disk, however they got there, or there is nothing left to save them to.
    public mutating func stop() { self = SaveRetry() }
}

/// A save that failed in a lock-screen or notification button: noted in the App Group, so the app can say so the next
/// time it is in front, even when iOS ended the process in between and the tick is gone.
public struct LockScreenFailureStore {
    static let key = "lockScreenSaveFailed"
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = GymStore.sharedDefaults) { self.defaults = defaults }

    private var notes: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    /// `setID`: the set that was to be ticked, nil for a skipped rest.
    public func record(setID: UUID?) {
        let note = setID?.uuidString ?? ""
        if !notes.contains(note) { defaults.set(notes + [note], forKey: Self.key) }
    }
    public var isNoted: Bool { !notes.isEmpty }
    public func clear() { defaults.removeObject(forKey: Self.key) }

    /// A save of `context` went through: drops the notes it settled (sets ticked by now or gone). A skipped rest cannot be
    /// looked up, so its note goes too, even one from an earlier run (as `clear()` did). A set still not ticked stays
    /// noted. Unreadable: the set notes stay.
    public func settle(in context: ModelContext) {
        let open = notes.compactMap(UUID.init(uuidString:)).filter { id in
            var d = FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            guard let sets = try? context.fetch(d) else { return true }
            return sets.first.map { !$0.isCompleted } ?? false
        }
        if open.isEmpty { clear() } else { defaults.set(open.map(\.uuidString), forKey: Self.key) }
    }

    public enum Missing: Equatable, Sendable { case set, rest }

    /// What is still missing in the store: a noted set counts until it is ticked after all, or gone.
    public func missing(in context: ModelContext) -> Missing? {
        for id in notes.compactMap(UUID.init(uuidString:)) {
            var d = FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            guard let sets = try? context.fetch(d) else { return .set } // unreadable: don't call it fine
            if let set = sets.first, !set.isCompleted { return .set }
        }
        return notes.contains("") ? .rest : nil
    }
}
