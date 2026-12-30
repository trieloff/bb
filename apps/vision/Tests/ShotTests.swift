import Foundation
import Testing
import UIKit

@testable import BBVision

/// A folder as a Mac has it, with pictures nobody took.
struct ShotSamples {
    let folder = URL.temporaryDirectory.appending(path: "Shots-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    @discardableResult
    func add(
        _ name: String, ago minutes: Double, size: CGSize = CGSize(width: 40, height: 20),
        isMarked: Bool = true, picture: UIImage? = nil
    ) throws -> URL {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = picture
            ?? UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
        // As the system does it: under another name first.
        let hidden = folder.appending(path: ".\(name)-x")
        try #require(picture.pngData()).write(to: hidden)
        if isMarked { try Self.mark(hidden) }
        let file = folder.appending(path: name)
        try FileManager.default.moveItem(at: hidden, to: file)
        try FileManager.default.setAttributes(
            [.creationDate: Date.now.addingTimeInterval(-60 * minutes)], ofItemAtPath: file.path)
        return file
    }

    /// A recording, or what there is of one.
    @discardableResult
    func add(_ name: String, ago minutes: Double, movie: Data, isMarked: Bool = true) throws -> URL {
        let file = folder.appending(path: name)
        try movie.write(to: file)
        if isMarked { try Self.mark(file, with: Shots.recordingMark) }
        try FileManager.default.setAttributes(
            [.creationDate: Date.now.addingTimeInterval(-60 * minutes)], ofItemAtPath: file.path)
        return file
    }

    static func movie(seconds: Double = 2) async throws -> Data {
        let file = try await SampleMovie.make(seconds: seconds)
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }

    static func mark(_ file: URL, _ isShot: Bool = true, with mark: String = Shots.mark) throws {
        let value = try PropertyListSerialization.data(fromPropertyList: isShot, format: .binary, options: 0)
        let result = value.withUnsafeBytes { setxattr(file.path, mark, $0.baseAddress, $0.count, 0, 0) }
        #expect(result == 0)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

/// The latest screenshots behind the plus button.
@MainActor
struct ShotTests {
    private let settings: UserDefaults
    private let samples: ShotSamples

    init() throws {
        let name = "ShotTests-\(UUID().uuidString)"
        settings = UserDefaults(suiteName: name)!
        samples = try ShotSamples()
    }

    private func tray(chosen isChosen: Bool = true) throws -> ShotTray {
        let folder = ShotFolder(settings: settings)
        if isChosen { try folder.keep(samples.folder) }
        return ShotTray(folder: folder, settings: settings)
    }

    private func names(_ tray: ShotTray) -> [String] {
        tray.folder?.shots.map(\.url.lastPathComponent) ?? []
    }

    private func until(_ isSo: () -> Bool) async throws {
        for _ in 0..<1000 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isSo())
    }

    // MARK: - What's a screenshot

    @Test func hasTheNewestFirstWhateverTheirNames() async throws {
        defer { samples.remove() }
        try samples.add("Bildschirmfoto 1.png", ago: 30)
        try samples.add("Capture.png", ago: 2)
        try samples.add("Another.png", ago: 600)
        try samples.add("Holiday.png", ago: 1, isMarked: false)
        try ShotSamples.mark(samples.add("Not one.png", ago: 1, isMarked: false), false)
        // One that isn't all there yet.
        let half = samples.folder.appending(path: "Half.png")
        try Data("x".utf8).write(to: half)
        try ShotSamples.mark(half)
        let shots = try await Shots.newest(in: samples.folder)
        #expect(shots.map(\.url.lastPathComponent) == ["Capture.png", "Bildschirmfoto 1.png", "Another.png"])
        #expect(shots.first?.shape == 2)
    }

    @Test func hasRecordingsAmongThemButNoOtherMovies() async throws {
        defer { samples.remove() }
        let movie = try await ShotSamples.movie(seconds: 12)
        try samples.add("Old.png", ago: 30)
        try samples.add("New.png", ago: 1)
        try samples.add("Bildschirmaufnahme.mov", ago: 3.1, movie: movie)
        try samples.add("Holiday.mov", ago: 2, movie: movie, isMarked: false)
        // One that isn't all there yet.
        try samples.add("Half.mov", ago: 0, movie: movie.prefix(100_000))
        let shots = try await Shots.newest(in: samples.folder)
        #expect(shots.map(\.url.lastPathComponent) == ["New.png", "Bildschirmaufnahme.mov", "Old.png"])
        #expect(shots.map(\.time) == [nil, "0:12", nil])
        #expect(shots[1].words == "Screen recording, 12 seconds, \(shots[1].made.when(from: .now, in: .sentence))")
        #expect(abs(shots[1].shape - 16.0 / 9) < 0.01)
        let pictures = try await Shots.newest(in: samples.folder, withRecordings: false)
        #expect(pictures.map(\.url.lastPathComponent) == ["New.png", "Old.png"])
    }

    @Test func readsOneAgainOnlyOnceItHasChanged() async throws {
        defer { samples.remove() }
        let file = try samples.add("One.mov", ago: 1, movie: try await ShotSamples.movie())
        let found = try #require(try await Shots.newest(in: samples.folder).first)
        #expect(found.length == .seconds(2))
        // What nobody could read there.
        let known = ShotFile(
            url: found.url, made: found.made, changed: found.changed, shape: 7, length: .seconds(99))
        #expect(try await Shots.newest(in: samples.folder, knowing: [known]) == [known])
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: file.path)
        #expect(try await Shots.newest(in: samples.folder, knowing: [known]).map(\.length) == [.seconds(2)])
    }

    @Test func hasOnlyTheLatest() async throws {
        defer { samples.remove() }
        for number in 0..<(Shots.most + 3) { try samples.add("\(number).png", ago: Double(number)) }
        let shots = try await Shots.newest(in: samples.folder)
        #expect(shots.map(\.url.lastPathComponent) == (0..<Shots.most).map { "\($0).png" })
    }

    @Test func tellsWhenItWasMade() async throws {
        defer { samples.remove() }
        try samples.add("One.png", ago: 2.1)
        let shot = try #require(await Shots.newest(in: samples.folder).first)
        #expect(shot.words == "Screenshot, \(shot.made.when(from: .now, in: .sentence))")
    }

    // MARK: - The switch

    @Test func isOffUntilSwitchedOnAndStaysSo() async throws {
        defer { samples.remove() }
        try samples.add("One.png", ago: 1)
        let tray = try tray()
        #expect(!tray.isOn)
        #expect(await !tray.open())
        #expect(!tray.isOpen && names(tray).isEmpty, "It looks although it's off")
        tray.isOn = true
        #expect(await tray.open() && tray.isOpen)
        let next = try self.tray(chosen: false)
        #expect(next.isOn)
        #expect(await next.open() && names(next) == ["One.png"], "The folder isn't remembered")
        next.isOn = false
        #expect(!next.isOpen && names(next).isEmpty)
    }

    @Test func staysShutWithoutAccessAndOpensOnceThereIs() async throws {
        defer { samples.remove() }
        try samples.add("One.png", ago: 1)
        let tray = try tray(chosen: false)
        tray.isOn = true
        #expect(await !tray.open())
        #expect(!tray.isOpen && tray.lack == .closed)
        try tray.folder?.keep(samples.folder)
        #expect(await tray.open())
        #expect(tray.isOpen && tray.lack == nil)
        samples.remove()
        tray.close()
        #expect(await !tray.open())
        #expect(tray.lack == .closed)
    }

    @Test func staysShutWithNothingToSee() async throws {
        defer { samples.remove() }
        try samples.add("Holiday.png", ago: 1, isMarked: false)
        let tray = try tray()
        tray.isOn = true
        #expect(await !tray.open())
        #expect(!tray.isOpen && tray.lack == ShotTray.Lack.none)
    }

    @Test func staysClosedIfClosedWhileItLooks() async throws {
        defer { samples.remove() }
        try samples.add("One.png", ago: 1)
        let (looks, look) = AsyncStream<Void>.makeStream()
        let (ends, end) = AsyncStream<Void>.makeStream()
        let folder = ShotFolder(settings: settings) { folder, _ in
            look.finish()
            for await _ in ends {}
            return try await Shots.newest(in: folder)
        }
        try folder.keep(samples.folder)
        let tray = ShotTray(folder: folder, settings: settings)
        tray.isOn = true
        async let opened = tray.open()
        for await _ in looks {}
        tray.close()
        end.finish()
        #expect(await !opened)
        #expect(!tray.isOpen && names(tray).isEmpty)
    }

    // MARK: - While it's open

    @Test func seesWhatComesAndGoes() async throws {
        defer { samples.remove() }
        let old = try samples.add("Old.png", ago: 5)
        let tray = try tray()
        tray.isOn = true
        await tray.open()
        #expect(names(tray) == ["Old.png"])
        try samples.add("New.png", ago: 0)
        try await until { names(tray) == ["New.png", "Old.png"] }
        try FileManager.default.removeItem(at: old)
        try await until { names(tray) == ["New.png"] }
        tray.close()
        try samples.add("Later.png", ago: 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(names(tray).isEmpty, "It still looks")
    }

    /// The folder says nothing of what's added to a file in it.
    @Test(arguments: [false, true])
    func hasARecordingOnceAllOfItIsThere(isOnItsWayBefore: Bool) async throws {
        defer { samples.remove() }
        try samples.add("Old.png", ago: 5)
        let movie = try await ShotSamples.movie()
        let tray = try tray()
        tray.isOn = true
        if !isOnItsWayBefore { await tray.open() }
        let file = try samples.add("New.mov", ago: 0, movie: movie.prefix(100_000))
        if isOnItsWayBefore { await tray.open() }
        try await Task.sleep(for: .milliseconds(1500))
        #expect(names(tray) == ["Old.png"])
        let writing = try FileHandle(forWritingTo: file)
        try writing.seekToEnd()
        try writing.write(contentsOf: movie.dropFirst(100_000))
        try writing.close()
        try await until { names(tray) == ["New.mov", "Old.png"] }
    }

    // MARK: - The plus button

    private func composer(with tray: ShotTray) -> Composer {
        let model = AppModel(defaults: settings, credentials: CredentialStore(service: "ShotTests"))
        let server = PromptServer(
            session: model.session(
                for: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)))
        return Composer(
            place: .newThread, server: server, drafts: DraftStore(server: "p", settings: settings), tray: tray)
    }

    /// It opens the tray and then, in the same place, the menu.
    @Test func opensTheTrayBeforeTheMenu() async throws {
        defer { samples.remove() }
        let tray = try tray()
        let composer = composer(with: tray)
        var menus = 0
        func tap() { composer.tapPlus { menus += 1 } }
        tap()
        #expect(menus == 1 && !tray.isOpen, "Off, it isn't as before")
        tray.isOn = true
        tap()
        try await until { menus == 2 }
        #expect(!tray.isOpen, "There's an empty tray")
        // It looks again each time.
        try samples.add("One.png", ago: 0)
        tap()
        try await until { tray.isOpen }
        #expect(menus == 2 && tray.hidesAttached)
        tap()
        #expect(menus == 3 && !tray.isOpen)
        tap()
        try await until { tray.isOpen }
        _ = composer.press(.escape)
        #expect(!tray.isOpen && menus == 3)
    }
}
