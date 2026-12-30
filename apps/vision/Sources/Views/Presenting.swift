import SwiftUI

/// A Mac takes its first look at a sheet or popover before it's in the window, and until then
/// it gets nothing of what's around the view that opens it. A view in it that insists on one of
/// the app's objects ends the app. So all of them open through these, which hand the objects over.
extension View {
    func presentsSheet<Sheet: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Sheet
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.sheet(isPresented: isPresented, onDismiss: onDismiss) { content().modifier(objects) }
        }
    }

    func presentsSheet<Item: Identifiable, Sheet: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Sheet
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.sheet(item: item) { content($0).modifier(objects) }
        }
    }

    func presentsPopover<Popover: View>(
        isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        @ViewBuilder content: @escaping () -> Popover
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor) {
                content().modifier(objects)
            }
        }
    }

    func presentsPopover<Item: Identifiable, Popover: View>(
        item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        @ViewBuilder content: @escaping (Item) -> Popover
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.popover(item: item, attachmentAnchor: attachmentAnchor) { content($0).modifier(objects) }
        }
    }

    func presentsCover<Cover: View>(
        isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.fullScreenCover(isPresented: isPresented) { content().modifier(objects) }
        }
    }

    func presentsCover<Item: Identifiable, Cover: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Cover
    ) -> some View {
        HandsOver(base: self) { base, objects in
            base.fullScreenCover(item: item) { content($0).modifier(objects) }
        }
    }
}

/// A question over whatever is open, also a sheet, where SwiftUI's own alert wouldn't come.
@MainActor
enum Question {
    /// - Parameter act: only if the person agrees. One question at a time: another is dropped.
    static func ask(_ title: String, agree: String, act: @escaping () -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var presenter = (scene?.keyWindow ?? scene?.windows.first)?.rootViewController else { return }
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        guard !(presenter is UIAlertController) else { return }
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: agree, style: .default) { _ in act() })
        presenter.present(alert, animated: true)
    }
}

/// The app's objects that views find around them, as far as they're there.
struct SharedObjects: ViewModifier {
    let model: AppModel?
    let places: AppPlaces?
    let conversation: Conversation?
    let look: PageLook?
    let show: PictureShow?
    let surface: SurfaceModel?

    func body(content: Content) -> some View {
        content
            .environment(model)
            .environment(places)
            .environment(conversation)
            .environment(look)
            .environment(show)
            .environment(surface)
    }
}

/// Finds them where something is opened from.
struct HandsOver<Base: View, Whole: View>: View {
    @Environment(AppModel.self) private var model: AppModel?
    @Environment(AppPlaces.self) private var places: AppPlaces?
    @Environment(Conversation.self) private var conversation: Conversation?
    @Environment(PageLook.self) private var look: PageLook?
    @Environment(PictureShow.self) private var show: PictureShow?
    @Environment(SurfaceModel.self) private var surface: SurfaceModel?
    let base: Base
    let whole: (Base, SharedObjects) -> Whole

    var body: some View {
        whole(
            base,
            SharedObjects(
                model: model, places: places, conversation: conversation, look: look, show: show,
                surface: surface))
    }
}
