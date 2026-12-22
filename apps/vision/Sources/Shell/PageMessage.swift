import SwiftUI

/// What page.js reports from a page on iPhone and iPad.
enum PageMessage: Equatable {
    case sidebar
    /// The theme chosen in bb's settings; nil follows the system.
    case theme(ColorScheme?)

    init?(json: String) {
        guard
            let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)),
            let message = value as? [String: Any]
        else { return nil }
        switch message["type"] as? String {
        case "sidebar":
            self = .sidebar
        case "theme":
            switch message["theme"] as? String {
            case "dark": self = .theme(.dark)
            case "light": self = .theme(.light)
            case "system": self = .theme(nil)
            default: return nil
            }
        default:
            return nil
        }
    }
}
