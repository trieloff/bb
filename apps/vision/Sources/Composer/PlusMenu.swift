import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What the plus button opens: the device's own pictures and files, what the page
/// has in the same menu, such as planning first, and who answers and how.
@MainActor
struct PlusMenu {
    let shell: WebShell
    let frame: CGRect

    private var composer: PageComposer { shell.composer }

    func elements(
        of menu: PageMenu, _ element: (PageMenu.Item) -> UIMenuElement
    ) -> [UIMenuElement] {
        let items = menu.sections.flatMap(\.items)
        var groups: [UIMenu] = []
        if items.contains(where: Self.attaches) {
            groups.append(
                UIMenu(
                    options: .displayInline, preferredElementSize: Self.size,
                    children: sources.map(action)))
        }
        let own = items.filter { !Self.attaches($0) }
        // The page's own things come first, then those of its plugins.
        let actions = own.filter { Self.known.contains($0.title) }
        // Side by side, so that the whole menu fits above a keyboard.
        groups.append(
            UIMenu(
                options: .displayInline, preferredElementSize: Self.size,
                children: [mention] + actions.map { item in
                    item.title == "Plan" ? renamed(item, "Plan first", element) : element(item)
                }))
        groups.append(UIMenu(options: .displayInline, children: settings))
        // What plugins add to the page's box, too.
        let others = composer.controls.filter { $0.kind == .other }
        let added = own.filter { !Self.known.contains($0.title) }.map(element) + others.map(press)
        if !added.isEmpty {
            groups.append(UIMenu(title: "From plugins", options: .displayInline, children: added))
        }
        return groups
    }

    #if os(visionOS)
        /// Side by side they'd lose their titles there.
        private static let size = UIMenu.ElementSize.large
    #else
        private static let size = UIMenu.ElementSize.medium
    #endif
    private static let known = ["Skills", "Plan", "Goal"]

    private static func attaches(_ item: PageMenu.Item) -> Bool { item.icon == "Paperclip" }

    private var sources: [AttachmentPicker.Source] {
        AttachmentPicker.Source.allCases.filter(\.isAvailable)
    }

    private func action(_ source: AttachmentPicker.Source) -> UIAction {
        UIAction(title: source.title, image: UIImage(systemName: source.symbol)) { _ in
            AttachmentPicker.present(source, for: shell, from: frame)
        }
    }

    /// Each says what's chosen now.
    private var settings: [UIAction] {
        let trailing = composer.footer?.trailing ?? []
        let model = composer.controls.first { $0.kind == .model }
        return [model.map { setting($0, title: "Model", symbol: "brain") }].compactMap(\.self)
            + trailing.filter { $0.kind == .other }.map { setting($0) }
            + trailing.filter { $0.kind == .context }.map(memory)
    }

    private func setting(
        _ control: PageComposer.Control, title: String? = nil, symbol: String? = nil
    ) -> UIAction {
        let title = title ?? control.title
        return UIAction(
            title: title, subtitle: control.label == title ? nil : control.label,
            image: UIImage(systemName: symbol ?? control.symbol ?? "slider.horizontal.3"),
            attributes: control.isDisabled ? .disabled : []
        ) { _ in
            afterwards {
                // It needs the keyboard's room.
                composer.interrupt()
                composer.press(control.id, from: .init(frame: frame))
            }
        }
    }

    private func memory(_ control: PageComposer.Control) -> UIAction {
        UIAction(
            title: "Memory", subtitle: "\(control.percent ?? 0)% full",
            image: UIImage(systemName: "memorychip")
        ) { _ in
            afterwards {
                guard shell.conversation.current?.context != nil else {
                    composer.press(control, at: frame)
                    return
                }
                // A popover points at the button, which the keyboard holds up.
                if UIDevice.current.userInterfaceIdiom == .phone { composer.interrupt() }
                composer.contextFrame = frame
                shell.showsContext = true
            }
        }
    }

    /// The menu closes the page's first.
    private func afterwards(_ act: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            act()
        }
    }

    private var mention: UIAction {
        UIAction(title: "Mention", image: UIImage(systemName: "at")) { _ in
            composer.insert("@")
        }
    }

    private func renamed(
        _ item: PageMenu.Item, _ title: String, _ element: (PageMenu.Item) -> UIMenuElement
    ) -> UIMenuElement {
        let made = element(item)
        (made as? UIAction)?.title = title
        return made
    }

    /// The page has it beside its box, where the app has no room for it.
    private func press(_ control: PageComposer.Control) -> UIAction {
        let symbol = PageMenuIcon.symbol(for: control.icon) ?? "puzzlepiece.extension"
        return UIAction(
            title: control.title,
            image: control.picture?.image?.fittingMenu ?? UIImage(systemName: symbol),
            attributes: control.isDisabled ? .disabled : [], state: control.isOn ? .on : .off
        ) { _ in
            afterwards { composer.press(control, at: frame) }
        }
    }
}

extension UIImage {
    fileprivate var fittingMenu: UIImage {
        let side = 24.0
        let scale = side / max(size.width, size.height, 1)
        let size = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(renderingMode)
    }
}

/// Lets the person choose pictures and files with the system's own views, and
/// attaches them.
@MainActor
final class AttachmentPicker: NSObject {
    enum Source: CaseIterable {
        case photos, camera, files

        var title: String {
            switch self {
            case .photos: "Photos"
            case .camera: "Camera"
            case .files: "Files"
            }
        }

        var symbol: String {
            switch self {
            case .photos: "photo.on.rectangle"
            case .camera: "camera"
            case .files: "doc"
            }
        }

        @MainActor var isAvailable: Bool {
            #if os(iOS)
                self != .camera || UIImagePickerController.isSourceTypeAvailable(.camera)
            #else
                self != .camera
            #endif
        }
    }

    private let composer: PageComposer
    /// The system's views only keep a weak reference to whom they tell.
    private static var current: AttachmentPicker?

    private init(composer: PageComposer) { self.composer = composer }

    static func present(_ source: Source, for shell: WebShell, from frame: CGRect) {
        guard var presenter = shell.webView.window?.rootViewController else { return }
        while let next = presenter.presentedViewController { presenter = next }
        let picker = AttachmentPicker(composer: shell.composer)
        guard let controller = picker.controller(for: source) else { return }
        current = picker
        shell.composer.interrupt()
        shell.composer.follow(.files, isOpen: true)
        controller.presentationController?.delegate = picker
        controller.popoverPresentationController?.sourceView = shell.webView
        controller.popoverPresentationController?.sourceRect =
            shell.webView.convert(frame, from: nil)
        presenter.present(controller, animated: true)
    }

    private func controller(for source: Source) -> UIViewController? {
        switch source {
        case .photos:
            var configuration = PHPickerConfiguration()
            // Otherwise a recording is written anew before the app has it.
            configuration.preferredAssetRepresentationMode = .current
            configuration.selectionLimit = 0
            configuration.selection = .ordered
            let controller = PHPickerViewController(configuration: configuration)
            controller.delegate = self
            return controller
        case .camera:
            #if os(iOS)
                let controller = UIImagePickerController()
                controller.sourceType = .camera
                controller.delegate = self
                return controller
            #else
                return nil
            #endif
        case .files:
            let controller = UIDocumentPickerViewController(
                forOpeningContentTypes: [.item], asCopy: true)
            controller.allowsMultipleSelection = true
            controller.delegate = self
            return controller
        }
    }

    private func end() {
        composer.follow(.files, isOpen: false)
        Self.current = nil
    }

    private func leave(_ controller: UIViewController) {
        controller.dismiss(animated: true) { self.end() }
    }
}

extension AttachmentPicker: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ controller: UIPresentationController) { end() }
}

extension AttachmentPicker: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        composer.attach(results.map(\.itemProvider))
        leave(picker)
    }
}

extension AttachmentPicker: UIDocumentPickerDelegate {
    func documentPicker(
        _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
        composer.attach(urls.compactMap { NSItemProvider(contentsOf: $0) })
        end()
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { end() }
}

#if os(iOS)
    extension AttachmentPicker: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
                let data = image.jpegData(compressionQuality: 0.85)
            {
                composer.attach(.init(name: "Photo.jpg", type: "image/jpeg", data: data))
            }
            leave(picker)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { leave(picker) }
    }
#endif
