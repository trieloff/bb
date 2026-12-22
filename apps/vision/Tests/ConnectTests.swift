import Foundation
import Testing

@testable import BBVision

struct ConnectTests {
    @Test func readsEveryPairingForm() throws {
        let json =
            #"{"code":"abcd-1234","serverUrl":"https://bee.getbb.app","apex":"https://getbb.app","expiresAt":1}"#
        let expected = ConnectPairing(code: "ABCD-1234", base: ConnectPairing.defaultBase)
        #expect(ConnectPairing.parse(json) == expected)
        #expect(ConnectPairing.parse(" abcd-1234\n") == expected)
        #expect(
            ConnectPairing.parse("bbvision://pair?code=abcd-1234&server=https://bee.getbb.app")
                == expected)
        #expect(
            ConnectPairing.parse(#"{"code":"abcd-1234","serverUrl":"https://bee.staging.test"}"#)?
                .base.absoluteString == "https://staging.test")
        #expect(ConnectPairing.parse("no code here") == nil)
        #expect(ConnectPairing.parse("{}") == nil)
    }

    @Test func namesRedeemFailures() {
        func failure(_ status: Int, _ error: String) -> ConnectClient.Failure {
            ConnectClient.redeemFailure(status: status, body: Data(#"{"error":"\#(error)"}"#.utf8))
        }
        #expect(failure(403, "machine-limit") == .deviceLimit)
        #expect(failure(409, "x") == .alreadyUsed)
        #expect(failure(410, "x") == .expired)
        #expect(failure(404, "x") == .invalidCode)
        #expect(failure(502, "x") == .unreachable("HTTP 502"))
    }

    /// The device credential opens every server on the account, so an answer
    /// naming a server elsewhere must not receive it.
    @Test func refusesServersOutsideBBConnect() throws {
        let base = ConnectPairing.defaultBase
        func handle(_ url: String) -> String? {
            ConnectClient.handle(of: URL(string: url)!, base: base)
        }
        #expect(handle("https://bee.getbb.app") == "bee")
        #expect(handle("https://bee.getbb.app.evil.com") == nil)
        #expect(handle("http://bee.getbb.app") == nil)
        #expect(handle("https://a.bee.getbb.app") == nil)
        #expect(handle("https://getbb.app") == nil)
    }

    @Test func matchesCookieDomains() {
        #expect(ConnectClient.cookieDomain(".getbb.app", covers: "bee.getbb.app"))
        #expect(ConnectClient.cookieDomain("bee.getbb.app", covers: "bee.getbb.app"))
        #expect(!ConnectClient.cookieDomain("getbb.app", covers: "evilgetbb.app"))
        #expect(!ConnectClient.cookieDomain("", covers: "bee.getbb.app"))
    }
}
