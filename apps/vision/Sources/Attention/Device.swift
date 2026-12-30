import Foundation

/// A device something can only be done on. This is the one place that decides what's for which:
/// `Attention` sorts by it as it's read, and every list and number has it from there.
enum Device: String, CaseIterable, Sendable {
    case iphone, ipad, mac, vision, watch, car
    /// One the app doesn't know yet.
    case other

    static let current: Self = {
        #if os(watchOS)
            .watch
        #elseif os(visionOS)
            .vision
        #elseif targetEnvironment(macCatalyst)
            .mac
        #else
            // UIDevice only says so on the main thread, and widgets are elsewhere.
            isIPad ? .ipad : .iphone
        #endif
    }()

    private static var isIPad: Bool {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated.hasPrefix("iPad")
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { $0.starts(with: "iPad".utf8) }
    }

    /// Whether something for these is to be shown here. For none, it's for any. The watch and
    /// the car go with the iPhone.
    func shows(_ devices: [Device]) -> Bool {
        if devices.isEmpty { return true }
        let own: [Device] = self == .iphone ? [.iphone, .watch, .car] : [self]
        return self != .other && devices.contains(where: own.contains)
    }

    var symbol: String {
        switch self {
        case .iphone: "iphone"
        case .ipad: "ipad"
        case .mac: "macbook"
        case .vision: "vision.pro"
        case .watch: "applewatch"
        case .car: "car"
        case .other: "questionmark.square.dashed"
        }
    }

    var name: String {
        switch self {
        case .iphone: "iPhone"
        case .ipad: "iPad"
        case .mac: "Mac"
        case .vision: "Apple Vision Pro"
        case .watch: "Apple Watch"
        case .car: "Car"
        case .other: "Another device"
        }
    }
}

extension Device: Decodable {
    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

extension Attention {
    /// With what's for this device in `entries`, and the rest apart.
    func meant(for device: Device) -> Self {
        var sorted = self
        let all = entries + elsewhere
        sorted.device = device
        sorted.entries = all.filter { device.shows($0.devices) }
        sorted.elsewhere = all.filter { !device.shows($0.devices) }.sorted(by: Entry.comesBefore)
        sorted.later?.removeAll { !device.shows($0.entry.devices) }
        return sorted
    }
}
