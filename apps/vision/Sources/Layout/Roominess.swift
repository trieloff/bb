import UIKit

extension UIDevice {
    /// Whether its windows have room for lists beside a thread: an iPad, or a Mac.
    var isRoomy: Bool { [.pad, .mac].contains(userInterfaceIdiom) }
}
