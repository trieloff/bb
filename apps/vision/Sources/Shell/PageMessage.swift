import SwiftUI

/// What the scripts in Resources report from a page.
enum PageMessage: Equatable {
    case sidebar
    case items([PageToolbar.Item])
    case level(id: String, level: Double)
    case header(PageToolbar.Header?)
    case places([PagePlaces.Place])
    /// Whether the page has sections of its own to go to, as settings do.
    case sections(Bool)
    case box(PageBox.State)
    /// The page or one of its plugins changed what's written; nil if that's gone.
    case draft(key: String, draft: String?)
    case conversation(PageConversation.State?)
    case dialog(PageDialog?)
    case notices(PageNotices.State)
    /// The theme chosen in bb's settings; nil follows the system.
    case theme(ColorScheme?)
    /// What the Decisions plugin shows of the thread's card changed.
    case card
    /// The voice conversation; nil without a plugin that hands it over.
    case talk(TalkReport?)
    case talkLevels(PageTalk.Levels)

    init?(json: String) {
        guard
            let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)),
            let message = value as? [String: Any]
        else { return nil }
        switch message["type"] as? String {
        case "sidebar":
            self = .sidebar
        case "card":
            self = .card
        case "talk":
            let report = Self.decode(TalkReport.self, message["talk"])
            // A call the app can't read still runs.
            guard report != nil || message["talk"] is NSNull else { return nil }
            self = .talk(report)
        case "talkLevels":
            guard let input = message["input"] as? Double, let output = message["output"] as? Double
            else { return nil }
            self = .talkLevels(
                .init(input: input, output: output, wave: message["wave"] as? [Double] ?? []))
        case "items":
            guard let items = Self.decode([PageToolbar.Item].self, message["items"]) else {
                return nil
            }
            self = .items(items)
        case "level":
            guard let id = message["id"] as? String, let level = message["level"] as? Double else {
                return nil
            }
            self = .level(id: id, level: level)
        case "header":
            self = .header(Self.decode(PageToolbar.Header.self, message["header"]))
        case "places":
            guard let places = Self.decode([PagePlaces.Place].self, message["places"]) else {
                return nil
            }
            self = .places(places)
        case "sections":
            self = .sections(message["isOffered"] as? Bool == true)
        case "box":
            guard let state = Self.decode(PageBox.State.self, message["box"]) else { return nil }
            self = .box(state)
        case "draft":
            guard let key = message["key"] as? String else { return nil }
            self = .draft(key: key, draft: message["draft"] as? String)
        case "conversation":
            self = .conversation(
                Self.decode(PageConversation.State.self, message["conversation"]))
        case "dialog":
            self = .dialog(Self.decode(PageDialog.self, message["dialog"]))
        case "notices":
            guard let state = Self.decode(PageNotices.State.self, message["notices"]) else {
                return nil
            }
            self = .notices(state)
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

    private static func decode<Value: Decodable>(_ type: Value.Type, _ value: Any?) -> Value? {
        guard let value, JSONSerialization.isValidJSONObject(value),
            let data = try? JSONSerialization.data(withJSONObject: value)
        else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
