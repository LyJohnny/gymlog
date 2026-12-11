import Foundation

/// Copies of the store taken before a new build opens it (a failed model upgrade must never be the end of his data).
/// `Backups/<build>/` next to the store, the newest `keep` builds kept. Only ever reads the live store files.
public enum StoreBackup {
    public static func folder(for store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "Backups")
    }

    /// Copies the store and its `-wal` / `-shm` files once per build. Nil when there is no store yet or this build
    /// already has a copy. Call before the store is opened. A copy is written to a temporary folder first and only
    /// renamed into place when complete, so a half-written backup never counts as this build's copy.
    @discardableResult
    public static func backupIfNeeded(store: URL, build: String, keep: Int = 3, fm: FileManager = .default) throws -> URL? {
        guard fm.fileExists(atPath: store.path), !build.isEmpty else { return nil }
        let root = folder(for: store)
        let target = root.appending(path: build)
        guard !fm.fileExists(atPath: target.path) else { return nil }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let partial = root.appending(path: ".partial-\(UUID().uuidString)")
        try fm.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            for suffix in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: store.path + suffix)
                guard fm.fileExists(atPath: source.path) else { continue }
                try fm.copyItem(at: source, to: partial.appending(path: source.lastPathComponent))
            }
            try fm.moveItem(at: partial, to: target)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
        prune(root, keep: keep, fm: fm)
        return target
    }

    /// Deletes all but the newest `keep` backup folders (by creation date); leftover partial folders go too.
    private static func prune(_ root: URL, keep: Int, fm: FileManager) {
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for item in items where item.lastPathComponent.hasPrefix(".partial-") { try? fm.removeItem(at: item) }
        let backups = items.filter { !$0.lastPathComponent.hasPrefix(".") }
            .map { ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        for (item, _) in backups.dropFirst(keep) { try? fm.removeItem(at: item) }
    }
}
