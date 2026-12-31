import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// On a Mac a sheet or popover may at first get none of the objects around it, and a view that
/// insists on one ends the app. A simulator gives them all, so this looks at what's handed over.
@MainActor
struct PresentingTests {
    @Test func opensEverythingThroughWhatHandsTheObjectsOver() throws {
        let opening = /\.(?:sheet|popover|fullScreenCover)\s*\(/
        let sources = try Self.sources()
        for (file, code) in sources where file != "Presenting.swift" {
            #expect(!code.contains(opening), "\(file) opens something without the app's objects")
        }
    }

    /// With a scheme of its own a sheet has the app behind it turn dark, too, for as long as it
    /// takes to come. A cover hides that.
    @Test func leavesWhatIsBehindASheetInItsColours() throws {
        let files = try Self.sources().filter { $0.code.contains(".preferredColorScheme(") }.map(\.file)
        #expect(files == ["TalkStage.swift"])
    }

    @Test func handsOverAllThatViewsAskFor() throws {
        let asking = /@Environment\(([A-Z]\w*)\.self\)/
        let asked = Set(try Self.sources().flatMap { $0.code.matches(of: asking).map { String($0.output.1) } })
        let nothing = SharedObjects(
            model: nil, places: nil, conversation: nil, look: nil, show: nil, surface: nil)
        let handed = Set(Mirror(reflecting: nothing).children.map { String(describing: type(of: $0.value)) })
        #expect(asked.map { "Optional<\($0)>" }.filter { !handed.contains($0) } == [])
    }

    @Test func givesWhatIsPresentedWhatIsAroundIt() async throws {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PresentingTests")!,
            credentials: CredentialStore(service: "PresentingTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        let finds = Finds()
        // What's presented is hosted by itself here, with nothing but what it's handed.
        let opener = HandsOver(base: EmptyView()) { _, objects in
            Alone(content: Finder(finds: finds).modifier(objects))
        }
        let staged = try StagedWindow(size: CGSize(width: 400, height: 400))
        staged.window.rootViewController = UIHostingController(
            rootView: opener.environment(model).environment(AppPlaces()).environment(conversation)
                .environment(PageLook()).environment(PictureShow()))
        staged.window.isHidden = false
        // A busy Mac takes its time to show it.
        let end = ContinuousClock.now + .seconds(20)
        while finds.first == nil, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(finds.first == ["model", "places", "conversation", "look", "show"])
    }

    private final class Finds { var first: [String]? }

    private struct Finder: View {
        @Environment(AppModel.self) private var model: AppModel?
        @Environment(AppPlaces.self) private var places: AppPlaces?
        @Environment(Conversation.self) private var conversation: Conversation?
        @Environment(PageLook.self) private var look: PageLook?
        @Environment(PictureShow.self) private var show: PictureShow?
        @Environment(SurfaceModel.self) private var surface: SurfaceModel?
        let finds: Finds

        var body: some View {
            Color.clear.onAppear {
                let all: [(String, Any?)] = [
                    ("model", model), ("places", places), ("conversation", conversation), ("look", look),
                    ("show", show), ("surface", surface),
                ]
                if finds.first == nil { finds.first = all.filter { $0.1 != nil }.map(\.0) }
            }
        }
    }

    /// Its own window has nothing to pass on.
    private struct Alone<Content: View>: UIViewRepresentable {
        let content: Content

        func makeUIView(context: Context) -> Holder { Holder() }

        func updateUIView(_ holder: Holder, context: Context) {
            guard let scene = holder.scene, holder.other == nil else { return }
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: content)
            window.isHidden = false
            holder.other = window
        }

        final class Holder: UIView {
            var other: UIWindow?
            var scene: UIWindowScene? { UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first }
        }
    }

    private static func sources() throws -> [(file: String, code: String)] {
        let folder = AppFiles.folder.appending(path: "Sources")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        let sources = try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
        try #require(sources.count > 100)
        return sources
    }
}
