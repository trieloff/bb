import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// A server with pictures for its projects, or an older one without.
private final class PictureStub: URLProtocol, @unchecked Sendable {
    static let host = "pictures.example.test"
    /// What the plugin answers; nil if it has no pictures.
    nonisolated(unsafe) static var answer: String?
    nonisolated(unsafe) static var picture = Data()
    private static let lock = NSLock()
    nonisolated(unsafe) private static var calls: [String] = []

    /// What was asked for, by the last part of its path.
    static func count(_ name: String) -> Int { lock.withLock { calls.count { $0 == name } } }
    static func startOver() { lock.withLock { calls = [] } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let name = url.lastPathComponent
        Self.lock.withLock { Self.calls.append(name) }
        let data: Data? =
            switch name {
            case "cover-picture": Self.picture
            case "listProjectPictures": Self.answer.map { Data(#"{"result":\#($0)}"#.utf8) }
            default: nil
            }
        let response = HTTPURLResponse(
            url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data ?? Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized)
struct ProjectPicturesTests {
    private static let profile = "project-pictures-tests"
    private let session = ServerSession(
        profile: ServerProfile(
            id: profile, label: "Pictures", serverURL: URL(string: "http://\(PictureStub.host)")!,
            mode: .direct), credentials: CredentialStore(service: "ProjectPicturesTests"),
        client: ConnectClient())

    init() {
        URLProtocol.registerClass(PictureStub.self)
        PictureStub.startOver()
        PictureStub.answer = nil
        PictureStub.picture = Self.wide
        ProjectPictures.forget(Self.profile)
    }

    /// Red at both ends, blue in the middle.
    private static var wide: Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: format).pngData {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            UIColor.blue.setFill()
            $0.fill(CGRect(x: 50, y: 0, width: 100, height: 100))
        }
    }

    private func answer(_ hashes: [String: String]) -> String {
        let projects = hashes.map {
            let kind = $0.value.hasPrefix("e") ? "picture" : "icon"
            return
                #"{"projectId":"\#($0.key)","hash":"\#($0.value)","width":200,"height":100,"kind":"\#(kind)"}"#
        }
        return #"{"picturePath":"p","projects":[\#(projects.joined(separator: ","))]}"#
    }

    private func until(_ isSo: () -> Bool) async throws {
        for _ in 0..<300 where !isSo() { try await Task.sleep(for: .seconds(0.1)) }
        #expect(isSo())
    }

    @Test func showsTheMiddleAsLargeAsItsPlace() throws {
        let look = try #require(ProjectPictures.look(Self.wide))
        #expect(look.tile.size == CGSize(width: 48, height: 48) && look.tile.scale == 3)
        #expect(look.sign.size == CGSize(width: 24, height: 24))
        #expect(look.sign.renderingMode == .alwaysOriginal)
        let pixel = try pixel(of: look.tile, x: 0)
        #expect(pixel[2] > 200 && pixel[0] < 60, "The ends are in it")
        #expect(ProjectPictures.look(Data("no picture".utf8)) == nil)
    }

    /// Red, green, blue and alpha, halfway down.
    private func pixel(of image: UIImage, x: Int) throws -> [UInt8] {
        let cut = try #require(image.cgImage?.cropping(to: CGRect(x: x, y: 72, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel
    }

    @Test func givesASharedIconTheColourOfEach() async throws {
        PictureStub.answer = answer(["a": "f1", "b": "f1", "alone": "f2", "own": "e1", "fork": "e1"])
        let pictures = ProjectPictures()
        pictures.attach(session)
        await pictures.readAll()
        let red = try #require(pictures.look(of: "a", hue: 25))
        let green = try #require(pictures.look(of: "b", hue: 145))
        #expect(red.tile.size == pictures.looks["a"]?.tile.size && red.tile.scale == 3)
        #expect(red.sign.size == CGSize(width: 24, height: 24))
        let (redder, greener) = (try pixel(of: red.tile, x: 72), try pixel(of: green.tile, x: 72))
        #expect(redder[0] > redder[1] && greener[1] > greener[0])
        #expect(pictures.look(of: "b", hue: 25)?.tile === red.tile, "It's drawn once for each colour")
        for id in ["alone", "own", "fork"] {
            #expect(pictures.look(of: id, hue: 25)?.tile === pictures.looks[id]?.tile)
        }
        #expect(pictures.look(of: "none", hue: 25) == nil)
    }

    @Test func loadsAnOwnersIconOnce() async throws {
        PictureStub.answer = answer(["a": "f1", "b": "f1", "c": "e2"])
        let pictures = ProjectPictures()
        pictures.attach(session)
        await pictures.readAll()
        #expect(Set(pictures.looks.keys) == ["a", "b", "c"])
        #expect(pictures.looks["a"]?.tile === pictures.looks["b"]?.tile)
        #expect(PictureStub.count("cover-picture") == 2)

        // The next time they're on the device, even if the server is of no help.
        PictureStub.answer = nil
        let later = ProjectPictures()
        later.attach(session)
        await later.readAll()
        try await until { later.looks.count == 3 }
        #expect(Set(later.looks.keys) == ["a", "b", "c"])
        #expect(PictureStub.count("cover-picture") == 2)
    }

    @Test func leavesAnOlderServerAlone() async {
        let pictures = ProjectPictures()
        pictures.attach(session)
        await pictures.readAll()
        await pictures.readAll()
        #expect(pictures.looks.isEmpty)
        #expect(PictureStub.count("listProjectPictures") == 1)
    }

    @Test func sortsAsAPersonDoes() {
        let names = ["zoo", "apps 10", "Beta", "Äpfel", "apps 2", "alpha", "3D", "Zebra", "12 months"]
        #expect(
            names.sorted(byName: \.self) == [
                "3D", "12 months", "alpha", "Äpfel", "apps 2", "apps 10", "Beta", "Zebra", "zoo",
            ])
    }

    @Test func sortsThePagesProjects() {
        func item(_ title: String, _ icon: String) -> PageMenu.Item {
            PageMenu.Item(
                id: title, title: title, subtitle: nil, icon: icon, checked: false, disabled: false,
                destructive: false, submenu: false, logo: nil, isSwitch: false)
        }
        func menu(_ title: String) -> PageMenu {
            PageMenu(
                title: title, search: nil, isList: false, isFurther: false,
                sections: [
                    .init(title: title, items: ["shop", "Docs", "app"].map { item($0, "Folder") }),
                    .init(title: nil, items: [item("No project", "FolderX"), item("Add", "Plus")]),
                ])
        }
        func titles(_ menu: PageMenu) -> [String] { menu.sections.flatMap(\.items).map(\.title) }
        #expect(titles(menu("Project").sorted) == ["app", "Docs", "shop", "No project", "Add"])
        #expect(titles(menu("Folder").sorted) == ["shop", "Docs", "app", "No project", "Add"])
    }

    @Test func standsForAProject() {
        func project(_ ids: [String]?) -> String {
            Coordinator(id: "t", projectIDs: ids, headline: nil, openQuestions: 0, openThreads: 0)
                .projectID(
                    of: ThreadSummary(
                        id: "t", projectID: "own", projectName: "Own", title: "T", state: .idle,
                        isUnread: false, isPinned: false, updatedAt: .now, parentID: nil,
                        createdAt: .now, attentionAt: .now, statusChangedAt: .now, pinOrder: nil))
        }
        #expect(project(nil) == "own" && project([]) == "own")
        #expect(project(["shop"]) == "shop" && project(["shop", "docs"]) == "own")
    }
}
