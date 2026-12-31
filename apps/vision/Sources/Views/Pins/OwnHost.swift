import SwiftUI
import UniformTypeIdentifiers

/// Views in a list that keep their own menus, drags and drops. A list takes those from all
/// it has and gives them to its rows as a whole, so a row with several cards would have the
/// menu of the first one, and nothing could be dropped between them. What they need of the
/// environment has to be handed over; only the system's settings are there anyway. Light or
/// dark is handed over here: once shown, the host would stay as it was when that changes.
///
/// SwiftUI opens no menus in here, so they're UIKit's. That one is the host's own and not
/// its content's, so it stays open when what's below it changes.
struct OwnHost<Content: View>: UIViewControllerRepresentable {
    /// What can be dropped here. Without it, that's for the content to say.
    var carried: Carried?
    /// What's held at a place, if there's anything with a menu.
    let held: @MainActor (_ place: CGPoint, _ size: CGSize) -> HeldPart?
    @ViewBuilder let content: Content

    /// While the list hasn't made room yet for one more row, the first one stays in place, and
    /// with it what a finger is over.
    struct Kept: View {
        let content: Content
        let scheme: ColorScheme

        var body: some View {
            content.frame(minHeight: 0, alignment: .top).environment(\.colorScheme, scheme)
        }
    }

    @MainActor
    final class Coordinator {
        let menus: HoldMenus
        let drops = Drops()

        init(menus: HoldMenus) { self.menus = menus }
    }

    private func kept(in context: Context) -> Kept {
        Kept(content: content, scheme: context.environment.colorScheme)
    }

    func makeCoordinator() -> Coordinator { Coordinator(menus: HoldMenus(held: held)) }

    func makeUIViewController(context: Context) -> UIHostingController<Kept> {
        let host = UIHostingController(rootView: kept(in: context))
        host.view.backgroundColor = .clear
        // The list hears of it when the cards need another row.
        host.sizingOptions = .intrinsicContentSize
        // It's laid out within what the list keeps clear of.
        host.safeAreaRegions = []
        host.view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator.menus))
        if carried != nil { host.view.addInteraction(UIDropInteraction(delegate: context.coordinator.drops)) }
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Kept>, context: Context) {
        context.coordinator.menus.held = held
        context.coordinator.drops.carried = carried
        host.rootView = kept(in: context)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiViewController host: UIHostingController<Kept>, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}

/// What's done with what someone drags here.
struct Carried {
    let type: UTType
    /// Whether it has just come or is on its way.
    let move: @MainActor (_ place: CGPoint, _ size: CGSize) -> Void
    let leave: @MainActor () -> Void
    /// It was let go, here or, after `leave`, elsewhere.
    let drop: @MainActor () -> Void
}

/// The system tells an app that's busy that a drag has left when it was let go, or tells it
/// nothing. So it isn't asked what happened, only where the finger was when the drag ended.
@MainActor
final class Drops: NSObject, UIDropInteractionDelegate {
    fileprivate var carried: Carried?
    private var isDone = false

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        carried.map { session.hasItemsConforming(toTypeIdentifiers: [$0.type.identifier]) } ?? false
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
        isDone = false
        follow(session, over: interaction.view)
    }

    func dropInteraction(
        _ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession
    ) -> UIDropProposal {
        follow(session, over: interaction.view)
        return UIDropProposal(operation: .move)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        follow(session, over: interaction.view)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        end(session, over: interaction.view)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        end(session, over: interaction.view)
    }

    private func follow(_ session: any UIDropSession, over view: UIView?) {
        guard let view, let carried, !isDone else { return }
        let place = session.location(in: view)
        if view.bounds.contains(place) { carried.move(place, view.bounds.size) } else { carried.leave() }
    }

    private func end(_ session: any UIDropSession, over view: UIView?) {
        guard !isDone else { return }
        follow(session, over: view)
        isDone = true
        carried?.drop()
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

    private func share(_ shared: Shared, from view: UIView) {
        var presenter = view.window?.rootViewController
        while let next = presenter?.presentedViewController, !next.isBeingDismissed { presenter = next }
        let sheet = UIActivityViewController(activityItems: [shared.item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = outline.boundingRect
        presenter?.present(sheet, animated: true)
    }
}
