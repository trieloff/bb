import Foundation
import Testing

@testable import BBVision

@MainActor
struct LinkCallTests {
    private func call(_ rest: String) throws -> LinkCall {
        let url = try #require(URL(string: "bb://x-callback-url/\(rest)"))
        guard case .call(let call)? = AppModel.link(url, on: "p") else {
            throw NotACall()
        }
        return call
    }

    private struct NotACall: Error {}

    @Test func readsWhatToDo() throws {
        #expect(
            try call("new-thread?project=proj_a&text=Fix%20it%20%26%20ship").deed
                == .success(.newThread(text: "Fix it & ship", projectID: "proj_a")))
        #expect(try call("new-thread").deed == .success(.newThread(text: nil, projectID: nil)))
        #expect(
            try call("reply?thread=thr_a&text=Yes").deed
                == .success(.reply(text: "Yes", threadID: "thr_a")))
        #expect(
            try call("open?thread=thr_a&message=4").deed
                == .success(.open(.page(path: "/threads/thr_a", message: 4))))
        #expect(try call("open?path=inbox").deed == .success(.open(.visit(.tab(.inbox)))))
        #expect(
            try call("open?path=%2Fsettings%2Fgeneral").deed
                == .success(.open(.page(path: "/settings/general"))))
    }

    @Test func refusesWhatItCannotDo() throws {
        #expect(try call("send?thread=thr_a").deed == .failure(.unknownAction))
        for wrong in [
            "reply?text=Yes", "reply?thread=..%2Fsettings", "new-thread?project=a%2Fb", "open",
            "open?path=pair%3Fcode%3DABCD", "open?path=x-callback-url%2Freply%3Fthread%3Dthr_a",
        ] {
            #expect(try call(wrong).deed == .failure(.incomplete), "\(wrong)")
        }
    }

    @Test func goesBack() throws {
        let call = try call(
            "reply?thread=thr_a&x-success=shortcuts%3A%2F%2Fcallback%3Fid%3D1&x-error=https%3A%2F%2Fexample.com&x-cancel=drafts%3A%2F%2F"
        )
        #expect(call.succeeded(with: "thr_a")?.absoluteString == "shortcuts://callback?id=1&thread=thr_a")
        #expect(call.succeeded(with: nil)?.absoluteString == "shortcuts://callback?id=1")
        #expect(call.cancelled?.absoluteString == "drafts://")
        let failure = try #require(call.failed(.noServer)?.absoluteString)
        #expect(failure.hasPrefix("https://example.com?errorCode=3&errorMessage=DoubbleVision%20isn"))
    }

    @Test func asksOnAMacUnlessThePersonActed() throws {
        let (app, site) = (try #require(URL(string: "shortcuts://")), try #require(URL(string: "https://example.com")))
        #expect(LinkCall.asks(before: app, hasActed: false, onMac: true))
        #expect(!LinkCall.asks(before: app, hasActed: true, onMac: true))
        #expect(!LinkCall.asks(before: site, hasActed: false, onMac: true))
        #expect(!LinkCall.asks(before: app, hasActed: false, onMac: false))
    }

    @Test func knowsWhatTheBoxHasAlready() {
        #expect("Look\nDeploy".hasLines("Deploy") && "Deploy".hasLines("Deploy"))
        #expect("a\nb\nc".hasLines("b\nc"))
        #expect(!"Do not deploy".hasLines("deploy") && !"".hasLines("deploy"))
    }

    @Test func goesNowhereElse() throws {
        for address in ["javascript:alert(1)", "file:///etc/passwd", "bb://work", "bbvision://work", "BB://work"] {
            let encoded = try #require(address.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
            #expect(try call("open?path=work&x-success=\(encoded)").succeeded(with: nil) == nil, "\(address)")
        }
    }
}
