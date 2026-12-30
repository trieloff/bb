import Foundation
import Testing

@testable import BBVision

struct WebCacheTests {
    @Test func removesTheAnswersAndLeavesTheWebPagesFiles() throws {
        let caches = URL.temporaryDirectory.appending(path: "caches-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: caches) }
        let folder = caches.appending(path: "app")
        for name in ["fsCachedData", "WebKit"] {
            try FileManager.default.createDirectory(
                at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        try Data("a thread".utf8).write(to: folder.appending(path: "Cache.db"))

        WebCache.removeKept(in: caches, of: "app")

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path()) == ["WebKit"])
    }
}
