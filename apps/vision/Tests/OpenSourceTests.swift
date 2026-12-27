import Foundation
import Testing

@testable import BBVision

struct OpenSourceTests {
    @Test(arguments: OpenSource.all) func hasEveryLicense(part: OpenSource) {
        #expect(part.license.localizedCaseInsensitiveContains("copyright") && part.license.count > 500)
    }

    @Test func namesWhoWroteA2UI() throws {
        let license = try #require(OpenSource.all.first { $0.name == "A2UI" }).license
        #expect(license.hasPrefix("Copyright 2024 Google LLC\n\nApache License Version 2.0"))
    }
}
