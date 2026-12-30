import SwiftUI
import WidgetKit

/// The next thing that waits for the person, on the Home Screen.
struct OneCard: Widget {
    nonisolated static let kind = "OneCard"
    /// Of all widgets that show what the server says.
    nonisolated static let kinds = [kind, Waterline.kind]

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind, intent: OneCardChoice.self, provider: OneCardTimeline()
        ) { entry in
            OneCardView(entry: entry)
        }
        .configurationDisplayName("Up next")
        .description("What waits for you, who’s at work, and what comes.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // The water at the bottom goes from edge to edge.
        .contentMarginsDisabled()
        .pushHandler(OneCardPush.self)
    }
}

struct OneCardTimeline: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OneCardEntry { .sample }

    func snapshot(for choice: OneCardChoice, in context: Context) async -> OneCardEntry {
        // The gallery shows what it can be, and at once.
        if context.isPreview { return .sample }
        let memory = await OneCardReader.shared.read(for: choice.coordinatorID)
        return OneCardPlan(memory, only: choice.coordinatorID, at: .now).entries.first ?? .sample
    }

    func timeline(for choice: OneCardChoice, in context: Context) async -> Timeline<OneCardEntry> {
        let memory = await OneCardReader.shared.read(for: choice.coordinatorID)
        let plan = OneCardPlan(
            memory, only: choice.coordinatorID, at: .now, isLarge: context.family == .systemLarge)
        await OneCardReader.shared.shows(plan, for: choice.coordinatorID)
        return Timeline(entries: plan.entries, policy: .after(plan.asksAgain))
    }
}

/// Apple's push service can have the widgets read anew. It wants this device's token
/// for it, which the app hands to whoever sends.
struct OneCardPush: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        // Without a widget there's nobody to tell.
        OneCardPushToken.current =
            widgets.isEmpty ? nil : pushInfo.token.map { String(format: "%02x", $0) }.joined()
    }
}

/// Where the widgets leave their token for the app.
enum OneCardPushToken {
    private static let key = "widgetPushToken"
    private static var defaults: UserDefaults? { AppGroup.id.flatMap(UserDefaults.init(suiteName:)) }

    /// In hexadecimal, as Apple's push service has it in its address. Nil without a
    /// widget, or without the right to pushes.
    static var current: String? {
        get { defaults?.string(forKey: key) }
        set { defaults?.set(newValue, forKey: key) }
    }
}
