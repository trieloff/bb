import Foundation
import JavaScriptCore
import Testing

@testable import BBVision

struct BridgeTests {
    @Test func readsMessages() {
        #expect(BridgeMessage(json: #"{"type":"ready","path":"/threads/a"}"#) == .ready(path: "/threads/a"))
        #expect(BridgeMessage(json: #"{"type":"ready","path":"//evil.com"}"#) == nil)
        #expect(
            BridgeMessage(json: #"{"type":"open-external","url":"https://example.com"}"#)
                == .openExternal(URL(string: "https://example.com")!))
        #expect(BridgeMessage(json: #"{"type":"open-external","url":"file:///etc"}"#) == nil)
        #expect(BridgeMessage(json: #"{"type":"haptic","kind":"impact-light"}"#) == .haptic(.light))
        #expect(BridgeMessage(json: #"{"type":"haptic","kind":"buzz"}"#) == nil)
        #expect(BridgeMessage(json: "nonsense") == nil)
    }

    @Test func answersEveryRequestItCannotServe() {
        func request(_ json: String) -> BridgeMessage? {
            BridgeMessage(json: #"{"type":"request","id":"r1","request":\#(json)}"#)
        }
        #expect(
            request(#"{"kind":"voice-recording","payload":{"action":"start"}}"#)
                == .request(id: "r1", .voice(.start)))
        #expect(
            request(#"{"kind":"open-application","payload":{"url":"slack://channel"}}"#)
                == .request(id: "r1", .openApplication(URL(string: "slack://channel")!)))
        for blocked in ["javascript:alert(1)", "file:///etc/passwd", "bbvision://pair?code=X"] {
            #expect(
                request(#"{"kind":"open-application","payload":{"url":"\#(blocked)"}}"#)
                    == .request(id: "r1", .unsupported("open-application")))
        }
        #expect(
            request(#"{"kind":"adopt-device","payload":{"code":"x"}}"#)
                == .request(id: "r1", .unsupported("adopt-device")))
    }

    /// The handshake is checked by a strict schema on the page, so its field
    /// names are a contract.
    @Test func describesItselfAsThePageExpects() throws {
        let profile = ServerProfile(
            id: "p", label: "Bee", serverURL: URL(string: "https://bee.getbb.app")!, mode: .connect)
        let handshake = BridgeHandshake(profile: profile, profiles: [profile], appVersion: "1.2")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(handshake))
        let fields = try #require(json as? [String: Any])
        #expect(
            Set(fields.keys) == [
                "bridgeVersion", "appVersion", "platform", "profileMode", "secureContext",
                "safeArea", "capabilities", "nativeDownloads", "servers",
            ])
        #expect(fields["platform"] as? String == "ios")
        #expect((fields["capabilities"] as? [String])?.contains("voice-recording") == true)
        let insecure = ServerProfile(
            id: "q", label: "LAN", serverURL: URL(string: "http://10.0.0.2")!, mode: .direct)
        #expect(
            !BridgeHandshake(profile: insecure, profiles: [], appVersion: "1").capabilities
                .contains("voice-recording"))
    }

    /// Runs the page's half of the bridge for real, both ways.
    @Test func carriesRequestsAndEvents() throws {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var window = this; var sent = []; var got = []; var result = null;
            function setTimeout() { return 1; } function clearTimeout() {}
            window.webkit = { messageHandlers: { bbShell: { postMessage: (m) => sent.push(m) } } };
            """)
        let source = try #require(Bundle.main.url(forResource: "bridge", withExtension: "js"))
        let profile = ServerProfile(
            id: "p", label: "</script>", serverURL: URL(string: "https://bee.getbb.app")!,
            mode: .connect)
        let handshake = BridgeHandshake(profile: profile, profiles: [profile], appVersion: "1")
        context.evaluateScript(
            try handshake.script(bridge: String(contentsOf: source, encoding: .utf8)))
        #expect(context.exception == nil)
        #expect(context.evaluateScript("window.bb.native.bridgeVersion").toInt32() == 6)

        context.evaluateScript(
            "window.bb.native.request('share', {text: 'hi'}).then((v) => { result = v.shared; });")
        let sent = try #require(context.evaluateScript("sent[0]").toString())
        guard case .request(let id, .share(_, let text, _)) = BridgeMessage(json: sent) else {
            Issue.record("The page's request didn't parse: \(sent)")
            return
        }
        #expect(text == "hi")
        context.evaluateScript(
            "window.bb.native.__receive({type:'response',id:'\(id)',response:{ok:true,result:{shared:true}}})")
        #expect(context.evaluateScript("result").toBool())

        context.evaluateScript(
            """
            var stop = window.bb.native.subscribe((e) => got.push(e.path));
            window.bb.native.__receive({type:'navigate',path:'/a'}); stop();
            window.bb.native.__receive({type:'navigate',path:'/b'});
            """)
        #expect(context.evaluateScript("got.join()").toString() == "/a")
    }
}
