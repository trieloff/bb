import Foundation
import Testing

@testable import BBVision

/// Lines that aren't messages say what threads are called, too.
struct ThreadNamesTests {
    private func told(_ words: String) -> String {
        MessageLinks.naming(words) { link in
            switch link {
            case .thread("thr_lamps00001", _): "Fix the lamps"
            case .project("proj_shop000001"): "Shop"
            default: nil
            }
        }
    }

    @Test(arguments: [
        ("Waiting for thr_lamps00001", "Waiting for Fix the lamps"),
        ("@thread:thr_lamps00001#msg=42 is done, @project:proj_shop000001 too", "Fix the lamps is done, Shop too"),
        ("bb thread show thr_lamps00001 --json", "bb thread show Fix the lamps --json"),
        ("Told thr_gone000001 and thr_lamps00001.", "Told thread and Fix the lamps."),
        ("Waits for the thread thr_gone000001 again", "Waits for the thread again"),
        ("cd /work/thr_lamps00001-1/shop", "cd /work/thr_lamps00001-1/shop"),
        ("Nothing to name", "Nothing to name"),
    ])
    func saysNamesForIDs(words: String, said: String) { #expect(told(words) == said) }

    @Test func asksOnlyForThreads() {
        let words = "thr_lamps00001 in proj_shop000001, not /tmp/thr_gone000001-1"
        #expect(MessageLinks.threads(in: words) == ["thr_lamps00001"])
    }
}
