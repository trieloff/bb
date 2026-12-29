import Network
import UIKit

/// How much may be done ahead of the person now.
struct ReadingRoom: Equatable, Sendable {
    /// What the device has to spare.
    struct Supply: Equatable, Sendable {
        var isOnBattery = false
        var isSavingPower = false
        var isHot = false
        /// A phone's network, or one shared by a phone.
        var isExpensive = false
        /// Low Data Mode.
        var isSavingData = false
    }

    /// How many threads, and how many of them at once.
    var threads: Int
    var atOnce: Int
    /// Whether to read what the cards in them say, which takes a request for each.
    var hasCards: Bool
    /// How many of the threads left last stay laid out, and how many of the next are already.
    var left = 0
    var next = 0

    init(_ supply: Supply, most: Int = Self.most, laysOut: Bool = Self.laysOut) {
        if supply.isSavingPower || supply.isSavingData || supply.isHot {
            // Only what the pointer is on, as the person is about to go there.
            (threads, atOnce, hasCards) = (0, 1, false)
            if laysOut { left = 1 }
        } else {
            let isShort = supply.isOnBattery || supply.isExpensive
            threads = isShort ? most / 2 : most
            atOnce = isShort || most < 10 ? 1 : 2
            hasCards = !supply.isExpensive
            if laysOut { (left, next) = isShort ? (1, 1) : (2, 3) }
        }
    }

    /// Only on a Mac, where each entry has a view to itself: elsewhere the messages on show would
    /// scroll less smoothly for it.
    static var laysOut: Bool {
        #if targetEnvironment(macCatalyst)
            true
        #else
            false
        #endif
    }

    /// Each takes some megabytes.
    static var most: Int {
        #if targetEnvironment(macCatalyst)
            10
        #elseif os(visionOS)
            6
        #else
            UIDevice.current.isRoomy ? 6 : 4
        #endif
    }
}

/// Keeps an eye on what the device has to spare.
@MainActor
final class Supplies {
    static let shared = Supplies()

    private let paths = NWPathMonitor()
    private var isExpensive = false
    private var isSavingData = false

    private init() {
        #if !os(visionOS)
            UIDevice.current.isBatteryMonitoringEnabled = true
        #endif
        paths.pathUpdateHandler = { path in
            let (isExpensive, isSavingData) = (path.isExpensive, path.isConstrained)
            Task { @MainActor in
                Supplies.shared.isExpensive = isExpensive
                Supplies.shared.isSavingData = isSavingData
            }
        }
        paths.start(queue: .global(qos: .utility))
    }

    var now: ReadingRoom.Supply {
        let process = ProcessInfo.processInfo
        #if os(visionOS)
            let isOnBattery = false
        #else
            let isOnBattery = UIDevice.current.batteryState == .unplugged
        #endif
        return ReadingRoom.Supply(
            isOnBattery: isOnBattery, isSavingPower: process.isLowPowerModeEnabled,
            isHot: process.thermalState == .serious || process.thermalState == .critical,
            isExpensive: isExpensive, isSavingData: isSavingData)
    }
}
