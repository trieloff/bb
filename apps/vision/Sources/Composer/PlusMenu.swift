import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What the plus button opens: the device's own pictures and files, ways to begin a
/// message, such as planning first, and who answers and how.
@MainActor
struct PlusMenu {
    let shell: WebShell
    let composer: Composer
    let frame: CGRect

    var elements: [UIMenuElement] {
        [
            // Side by side, so that the whole menu fits above a keyboard.
            UIMenu(
                options: .displayInline, preferredElementSize: Self.size,
                children: AttachmentPicker.Source.allCases.filter(\.isAvailable).map(action)),
            UIMenu(
                options: .displayInline,
                children: [ShotSwitch(shell: shell, composer: composer).action] + (beginnings.isFull ? [mention] : [])),
            UIMenu(
                options: .displayInline, preferredElementSize: Self.size,
                children: (beginnings.isFull ? [] : [mention]) + beginnings.actions.map(action)),
            UIMenu(options: .displayInline, children: settings),
            UIMenu(options: .displayInline, children: added),
        ]
    }

    #if os(visionOS)
        /// Side by side they'd lose their titles there.
        private static let size = UIMenu.ElementSize.large
        private static let mostInARow = Int.max
    #else
        private static let size = UIMenu.ElementSize.medium
        private static let mostInARow = 3
    #endif

    /// What an agent offers to begin with, and whether that fills a row of tiles. Mentioning
    /// then has a line of its own, for no tile to stand alone.
    private var beginnings: (actions: [PromptOptions.Action], isFull: Bool) {
        let actions = composer.options?.actions ?? []
        return (actions, actions.count >= Self.mostInARow)
    }

    private func action(_ source: AttachmentPicker.Source) -> UIAction {
        UIAction(title: source.title, image: UIImage(systemName: source.symbol)) { _ in
            AttachmentPicker.present(source, for: composer, in: shell, from: frame)
        }
    }

    private var mention: UIAction {
        UIAction(title: "Mention", image: UIImage(systemName: "at")) { _ in composer.insert("@") }
    }

    private func action(_ action: PromptOptions.Action) -> UIAction {
        let (title, symbol) =
            switch action.kind {
            case .skills: ("Skills", "wrench.and.screwdriver")
            case .plan: ("Plan first", "list.clipboard")
            case .goal: ("Goal", "target")
            }
        return UIAction(title: title, image: UIImage(systemName: symbol)) { _ in
            composer.begin(with: action)
        }
    }

    // MARK: - Who answers, and how

    private var settings: [UIMenuElement] {
        guard let options = composer.options else { return [memory].compactMap(\.self) }
        return [
            submenu("Model", "brain", options.models, options.model, .model, more: options.moreModels),
            submenu("Reasoning", "lightbulb", options.efforts, options.effort, .effort),
            submenu("Permissions", "hand.raised", options.modes, options.mode, .mode),
            submenu("Speed", "gauge.with.dots.needle.67percent", options.tiers, options.tier, .tier),
            memory,
        ].compactMap(\.self)
    }

    /// Nil if there's no choice.
    private func submenu(
        _ title: String, _ symbol: String, _ choices: [PromptOption], _ chosen: String?,
        _ choice: Composer.Choice, more: [PromptOption] = []
    ) -> UIMenu? {
        guard choices.count + more.count > 1 else { return nil }
        var children: [UIMenuElement] = choices.map { action($0, chosen, choice) }
        if !more.isEmpty {
            children.append(
                UIMenu(title: "More", children: more.map { action($0, chosen, choice) }))
        }
        let menu = UIMenu(
            title: title, image: UIImage(systemName: symbol), options: .singleSelection,
            children: children)
        menu.subtitle = (choices + more).first { $0.id == chosen }?.title
        return menu
    }

    private func action(
        _ option: PromptOption, _ chosen: String?, _ choice: Composer.Choice
    ) -> UIAction {
        UIAction(
            title: option.title, subtitle: option.detail,
            attributes: option.isDisabled ? .disabled : [], state: option.id == chosen ? .on : .off
        ) { _ in composer.choose(option.id, as: choice) }
    }

    private var memory: UIAction? {
        guard let usage = composer.conversation()?.context else { return nil }
        let share = usage.share.formatted(.percent.precision(.fractionLength(0)))
        return UIAction(
            title: "Memory", subtitle: share, image: UIImage(systemName: "memorychip")
        ) { _ in
            // The menu closes first.
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                // A popover points at the button, which the keyboard holds up.
                if UIDevice.current.userInterfaceIdiom == .phone { composer.interrupt() }
                composer.contextFrame = frame
                shell.showsContext = true
            }
        }
    }

    // MARK: - From plugins

    /// What they have in the page's menu, and beside its box.
    private var added: [UIMenuElement] {
        let buttons = shell.composer === composer ? shell.box.state?.buttons ?? [] : []
        return PluginItems(shell, composer, .plus, frame).elements + buttons.map(press)
    }

    private func press(_ button: PageBox.Button) -> UIAction {
        let symbol = PageMenuIcon.symbol(for: button.icon) ?? "puzzlepiece.extension"
        return UIAction(
            title: button.title,
            image: button.picture?.image?.fittingMenu ?? UIImage(sign: symbol),
            attributes: button.isDisabled ? .disabled : [], state: button.isOn ? .on : .off
        ) { _ in
            Task {
                await composer.shareNow()
                try? await Task.sleep(for: .milliseconds(300))
                shell.box.press(button, at: frame)
            }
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
            case .files: "document"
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

    private let composer: Composer
    /// The system's views only keep a weak reference to whom they tell.
    private static var current: AttachmentPicker?

    private init(composer: Composer) { self.composer = composer }

    static func present(
        _ source: Source, for composer: Composer, in shell: WebShell, from frame: CGRect
    ) {
        guard var presenter = shell.webView.window?.rootViewController else { return }
        while let next = presenter.presentedViewController { presenter = next }
        let picker = AttachmentPicker(composer: composer)
        guard let controller = picker.controller(for: source) else { return }
        current = picker
        composer.tray.close()
        composer.interrupt()
        composer.follow(.files, isOpen: true)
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
