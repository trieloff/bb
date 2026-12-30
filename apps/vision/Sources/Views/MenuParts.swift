import SwiftUI

/// One thing to choose in a menu, whoever shows it.
@MainActor
struct Deed: Identifiable {
    let title: String
    var symbol: String?
    /// What VoiceOver says instead, where the title leaves something out.
    var spoken: String?
    var isDestructive = false
    var isDisabled = false
    /// Whether it's switched on, for what can be.
    var isOn: Bool?
    let perform: @MainActor () -> Void

    nonisolated var id: String { title }
}

/// What the system's sheet gets.
enum Shared: Equatable {
    case link(URL)
    case words(String)

    var item: Any {
        switch self {
        case .link(let link): link
        case .words(let words): words
        }
    }
}

/// What a menu consists of. SwiftUI's menus and UIKit's are both made of it, so that a card
/// and a row offer the same.
@MainActor
enum MenuPart: Identifiable {
    case deed(Deed)
    /// Beside each other, as signs.
    case signs([Deed])
    case section([MenuPart])
    case menu(title: String, symbol: String, [MenuPart])
    case share(Shared)

    nonisolated var id: String {
        switch self {
        case .deed(let deed): deed.id
        case .signs: "signs"
        case .section(let parts): "section \(parts.first?.id ?? "")"
        case .menu(let title, _, _): title
        case .share: "share"
        }
    }
}

struct DeedButton: View {
    let deed: Deed

    var body: some View {
        if let isOn = deed.isOn {
            Toggle(isOn: Binding { isOn } set: { _ in deed.perform() }) { label }
        } else {
            Button(role: deed.isDestructive ? .destructive : nil, action: deed.perform) { label }
                .disabled(deed.isDisabled)
                .accessibilityLabel(deed.spoken ?? deed.title)
        }
    }

    @ViewBuilder
    private var label: some View {
        if let symbol = deed.symbol { Label(deed.title, sign: symbol) } else { Text(deed.title) }
    }
}

struct MenuParts: View {
    let parts: [MenuPart]

    init(_ parts: [MenuPart]) { self.parts = parts }

    var body: some View { ForEach(parts) { Part(part: $0) } }

    private struct Part: View {
        let part: MenuPart

        var body: some View {
            switch part {
            case .deed(let deed): DeedButton(deed: deed)
            case .signs(let deeds): ControlGroup { ForEach(deeds) { DeedButton(deed: $0) } }
            case .section(let parts): Section { MenuParts(parts) }
            case .menu(let title, let symbol, let parts):
                Menu {
                    MenuParts(parts)
                } label: {
                    Label(title, sign: symbol)
                }
            case .share(.link(let link)): ShareLink(item: link)
            case .share(.words(let words)): ShareLink(item: words)
            }
        }
    }
}

extension UIMenu {
    /// - Parameter share: shows the system's sheet.
    convenience init(_ parts: [MenuPart], share: @escaping @MainActor (Shared) -> Void) {
        self.init(children: parts.map { $0.element(share) })
    }
}

extension MenuPart {
    fileprivate func element(_ share: @escaping @MainActor (Shared) -> Void) -> UIMenuElement {
        switch self {
        case .deed(let deed): deed.element
        case .signs(let deeds):
            UIMenu(
                options: .displayInline, preferredElementSize: .medium, children: deeds.map(\.element))
        case .section(let parts):
            UIMenu(options: .displayInline, children: parts.map { $0.element(share) })
        case .menu(let title, let symbol, let parts):
            UIMenu(
                title: title, image: UIImage(sign: symbol),
                children: parts.map { $0.element(share) })
        case .share(let shared):
            UIAction(title: "Share…", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                share(shared)
            }
        }
    }
}

extension Deed {
    fileprivate var element: UIAction {
        var attributes: UIMenuElement.Attributes = []
        if isDestructive { attributes.insert(.destructive) }
        if isDisabled { attributes.insert(.disabled) }
        let action = UIAction(
            title: title, image: symbol.flatMap { UIImage(sign: $0) }, attributes: attributes,
            state: isOn == true ? .on : .off
        ) { _ in perform() }
        action.accessibilityLabel = spoken
        return action
    }
}
