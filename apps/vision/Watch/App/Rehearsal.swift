#if DEBUG
    import SwiftUI

    /// Lets the UI tests share a launch, as the iPhone app's do. Before each, the
    /// stand-in server has the app begin anew. Only a debug build with the launch
    /// argument `-rehearse <address of the server>` does so.
    @MainActor
    enum Rehearsal {
        /// What a test begins with.
        private struct Order: Decodable {
            /// Nil begins without a server.
            let server: URL?
            /// With one, the server is behind bb connect.
            let credential: String?
            /// What the iPhone hands over comes to an app that already runs.
            let isHandedOver: Bool?
            /// How many seconds an answer can be taken back, if the test depends on it.
            let undoTime: Double?
            /// As with the wrist down.
            let isLowered: Bool?
        }

        static func follow(_ wrist: Wrist) async {
            guard let address = UserDefaults.standard.string(forKey: "rehearse"),
                let server = URL(string: address)
            else { return }
            let network = URLSession(configuration: .ephemeral)
            var next = URLRequest(url: server.appending(path: "stand-in/next"))
            next.timeoutInterval = 60 * 60
            var begun = URLRequest(url: server.appending(path: "stand-in/begun"))
            begun.httpMethod = "POST"
            while !Task.isCancelled {
                do {
                    let order = try JSONDecoder().decode(
                        Order.self, from: try await network.data(for: next).0)
                    await begin(order, wrist)
                    _ = try await network.data(for: begun)
                } catch {
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }

        private static func begin(_ order: Order, _ wrist: Wrist) async {
            wrist.voice.cancel()
            wrist.line.hangUp()
            wrist.line.forget()
            // On a slow Mac the offer would be gone before a test gets to it.
            let usual = UserDefaults.standard.bool(forKey: "lingers") ? 120 : AttentionAnswer.holdTime
            wrist.desk.holdTime = order.undoTime ?? usual
            wrist.desk.isLowered = order.isLowered == true
            let handover = Handover(
                server: order.server.map {
                    ServerProfile(
                        id: "test", label: "Test", serverURL: $0,
                        mode: order.credential == nil ? .direct : .connect)
                }, credential: order.credential)
            if order.isHandedOver != true {
                wrist.phone.take(Handover())
                wrist.desk.beginsAnew += 1
            }
            wrist.phone.take(handover)
            await wrist.desk.refresh()
        }
    }

    /// Has the views begin anew whenever a UI test does.
    struct Rehearsed: ViewModifier {
        let wrist: Wrist

        func body(content: Content) -> some View {
            content
                .id(wrist.desk.beginsAnew)
                .transformEnvironment(\.redactionReasons) {
                    if wrist.desk.isLowered { $0.insert(.privacy) }
                }
                .task { await Rehearsal.follow(wrist) }
        }
    }
#endif
