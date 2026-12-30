import Foundation

/// The system keeps the answers of every request in a file of its own, a thread's
/// messages too. The app asks bb for them all day and never reads that file:
/// over a night it wrote 2 GB.
enum WebCache {
    /// Before the first request: the shared session takes the cache there is then.
    static func keepNothing() {
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)
        Task.detached(priority: .utility) { removeKept(in: .cachesDirectory) }
    }

    /// What earlier versions left. The web pages' own files are in the same folder and stay.
    static func removeKept(in caches: URL, of app: String? = Bundle.main.bundleIdentifier) {
        guard let app else { return }
        let folder = caches.appending(path: app)
        for name in ["Cache.db", "Cache.db-shm", "Cache.db-wal", "fsCachedData"] {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
