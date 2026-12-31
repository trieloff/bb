import ARKit
import QuartzCore

/// Where the person's head is, and the place in the room the orb was left at. Neither takes a
/// permission, and both are only known in the room, not beside other apps.
@MainActor
final class OrbWorld {
    /// Where it was left, and how large.
    struct Kept: Codable, Equatable {
        let anchor: UUID
        let size: Float
    }

    private let session = ARKitSession()
    private let tracking = WorldTrackingProvider()
    private let defaults: UserDefaults
    private static let key = "orbPlace"

    init(defaults: UserDefaults) { self.defaults = defaults }

    private var kept: Kept? {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key) }
    }

    var head: simd_float4x4? {
        guard tracking.state == .running, let head = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()),
            head.isTracked
        else { return nil }
        // At first it may be where the room has its origin, which is on the floor.
        let place = head.originFromAnchorTransform
        return length(place.place) > 0.05 ? place : nil
    }

    /// Waits a moment for the head, and for the place it was left at.
    func begin() async -> (head: simd_float4x4?, left: (place: SIMD3<Float>, size: Float)?) {
        guard WorldTrackingProvider.isSupported, (try? await session.run([tracking])) != nil else { return (nil, nil) }
        var left: (SIMD3<Float>, Float)?
        let end = ContinuousClock.now + .seconds(0.8)
        while ContinuousClock.now < end {
            if left == nil, let kept, let anchor = await tracking.allAnchors?.first(where: { $0.id == kept.anchor }),
                anchor.isTracked
            {
                left = (anchor.originFromAnchorTransform.place, kept.size)
            }
            if let head, kept == nil || left != nil { return (head, left) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return (head, left)
    }

    func end() { session.stop() }

    /// Remembers where it is now. The system forgets it if the room isn't known.
    func keep(_ place: SIMD3<Float>, size: Float) async {
        guard tracking.state == .running else { return }
        let old = kept?.anchor
        var spot = matrix_identity_float4x4
        spot[3] = SIMD4(place, 1)
        let anchor = WorldAnchor(originFromAnchorTransform: spot)
        guard (try? await tracking.addAnchor(anchor)) != nil else { return }
        kept = Kept(anchor: anchor.id, size: size)
        if let old { try? await tracking.removeAnchor(forID: old) }
    }
}
