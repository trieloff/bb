import ImageIO
import UIKit
import UniformTypeIdentifiers

/// The orb's frames in the car. They're files, as iOS may refuse to draw them while the iPhone
/// is locked, and one set goes with light and dark. With what a talk is about in its metal
/// it's painted ahead of the talk. Nobody waits for that: until all of it is there, and
/// without a thread, the orb has the icon's light.
@MainActor
final class CarOrb {
    typealias Frames = [CarPlan.Voice: [UIImage]]

    /// Whom the talk would be about. The look may be another thread's, such as its coordinator's.
    struct Subject: Equatable, Sendable {
        let threadID: String
        let look: ThreadLook
    }

    private var subject: Subject?
    private var frames: Frames?
    private(set) var painting: Task<Void, Never>?
    /// With the icon's light. Read once for as long as the car is there: CarPlay keeps the
    /// pictures of every talk anyway, and would keep another set of them each time.
    let plain: Task<Frames, Never>

    init() {
        let isStill = UIAccessibility.isReduceMotionEnabled
        plain = Task { await Self.read(isStill: isStill) }
    }

    @concurrent
    nonisolated private static func read(isStill: Bool) async -> Frames {
        var all: Frames = [:]
        for state in CarPlan.Voice.allCases {
            all[state] = CarSign.files(of: state, in: "Orb", isStill: isStill)
                .compactMap { file in (try? Data(contentsOf: file)).flatMap(CarSign.unpacked) }
        }
        return all
    }

    /// Paints for this thread and lets go of what was there for another. Nil lets go of all.
    /// - Parameter load: brings a picture by its hash, or nil if it doesn't come.
    /// - Parameter isStill: for one frame of each state.
    func mirror(
        _ subject: Subject?, isStill: Bool = UIAccessibility.isReduceMotionEnabled,
        load: @escaping @MainActor (String) async -> CGImage?
    ) {
        guard subject != self.subject else { return }
        painting?.cancel()
        (self.subject, frames, painting) = (subject, nil, nil)
        guard let look = subject?.look else { return }
        painting = Task { [weak self] in
            var pictures: [CGImage] = []
            if let hash = look.picture {
                guard let picture = await load(hash) else {
                    // The next time it may come.
                    if !Task.isCancelled { self?.subject = nil }
                    return
                }
                pictures = [picture]
            }
            let mirrored = await OrbSubject.of(pictures, look.drawing, hue: look.hue)
            let painted = await Self.paint(mirrored, isStill: isStill)
            if !Task.isCancelled { self?.frames = painted }
        }
    }

    /// Nil if it isn't all there. The states that mirror nothing are left out.
    func frames(about threadID: String?) -> Frames? { threadID != nil && subject?.threadID == threadID ? frames : nil }

    /// Four states side by side, and in each one frame after the other, so that the talk keeps
    /// the rest of the processor.
    @concurrent
    nonisolated private static func paint(_ subject: OrbSubject, isStill: Bool) async -> Frames? {
        await withTaskGroup(of: (CarPlan.Voice, [UIImage])?.self) { group in
            for state in CarPlan.Voice.allCases where state.orb.loop > 0 {
                let files = CarSign.files(of: state, in: "OrbMaps", isStill: isStill)
                group.addTask(priority: .utility) {
                    var frames: [UIImage] = []
                    for file in files {
                        guard !Task.isCancelled, let map = await map(file) else { return nil }
                        let frame = autoreleasepool { OrbPaint.frame(map, about: subject).flatMap(packed) }
                        guard let frame else { return nil }
                        frames.append(frame)
                    }
                    return frames.isEmpty ? nil : (state, frames)
                }
            }
            var all: Frames = [:]
            for await done in group {
                guard let (state, frames) = done else {
                    group.cancelAll()
                    return nil
                }
                all[state] = frames
            }
            return all
        }
    }

    /// Whoever reads one waits for the system's decoder. On Swift's own threads, which are as few
    /// as the processor has cores, several who wait keep all else from going on, a talk included.
    nonisolated private static let reading = DispatchQueue(label: "orb", qos: .utility)

    nonisolated private static func map(_ file: URL) async -> CGImage? {
        await withCheckedContinuation { next in
            reading.async {
                let map = autoreleasepool {
                    CGImageSourceCreateWithURL(file as CFURL, nil).flatMap {
                        CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
                    }
                }
                next.resume(returning: map)
            }
        }
    }

    /// CarPlay keeps the pictures of every talk for as long as the app runs, and as pixels
    /// those of one would take 43 MB.
    nonisolated private static func packed(_ frame: CGImage) -> UIImage? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(target, frame, nil)
        return CGImageDestinationFinalize(target) ? CarSign.unpacked(data as Data) : nil
    }
}
