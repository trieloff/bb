import SwiftUI

/// Views in a list that keep their own menus, drags and drops. A list takes those from all
/// it has and gives them to its rows as a whole, so a row with several cards would have the
/// menu of the first one, and nothing could be dropped between them. What they need of the
/// environment has to be handed over; only the system's settings are there anyway.
///
/// SwiftUI opens no menus in here, so they're UIKit's. That one is the host's own and not
/// its content's, so it stays open when what's below it changes.
struct OwnHost<Content: View>: UIViewControllerRepresentable {
    /// What's held at a place, if there's anything with a menu.
    let held: @MainActor (_ place: CGPoint, _ size: CGSize) -> HeldPart?
    @ViewBuilder let content: Content

    func makeCoordinator() -> HoldMenus { HoldMenus(held: held) }

    func makeUIViewController(context: Context) -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        // It's laid out within what the list keeps clear of.
        host.safeAreaRegions = []
        host.view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Content>, context: Context) {
        context.coordinator.held = held
        host.rootView = content
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiViewController host: UIHostingController<Content>, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}

struct HeldPart {
    let outline: Path
    let menu: [MenuPart]
}

@MainActor
final class HoldMenus: NSObject, UIContextMenuInteractionDelegate {
    fileprivate var held: @MainActor (CGPoint, CGSize) -> HeldPart?
    /// What the menu that's open belongs to.
    private var outline = Path()

    fileprivate init(held: @escaping @MainActor (CGPoint, CGSize) -> HeldPart?) { self.held = held }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let view = interaction.view, let part = held(location, view.bounds.size) else { return nil }
        outline = part.outline
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(part.menu) { self?.share($0, from: view) }
        })
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview(in: interaction.view)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview(in: interaction.view)
    }

    /// Only the card is lifted, not all of them.
    private func preview(in view: UIView?) -> UITargetedPreview? {
        guard let view, view.window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(cgPath: outline.cgPath)
        return UITargetedPreview(view: view, parameters: parameters)
    }

    private func share(_ link: URL, from view: UIView) {
        var presenter = view.window?.rootViewController
        while let next = presenter?.presentedViewController, !next.isBeingDismissed { presenter = next }
        let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = outline.boundingRect
        presenter?.present(sheet, animated: true)
    }
}
