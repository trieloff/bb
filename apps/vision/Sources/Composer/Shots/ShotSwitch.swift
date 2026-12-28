import SwiftUI
import UniformTypeIdentifiers

/// The entry in the plus button's menu that has it show the latest screenshots.
@MainActor
struct ShotSwitch {
    let shell: WebShell
    let composer: Composer

    private var tray: ShotTray { composer.tray }

    var action: UIAction {
        let isOn = tray.isOn
        return UIAction(
            title: "Recent screenshots", subtitle: isOn ? tray.lack?.words : nil,
            image: UIImage(systemName: "camera.viewfinder"), state: isOn && tray.lack == nil ? .on : .off
        ) { _ in flip() }
    }

    /// One that's on but has nothing is tried again.
    private func flip() {
        guard !tray.isOn || tray.lack != nil else {
            tray.isOn = false
            return
        }
        tray.isOn = true
        Task {
            if await composer.openTray() { return }
            #if targetEnvironment(macCatalyst)
                guard let folder = tray.folder else { return }
                ShotFolderPanel.present(for: composer, in: shell) { chosen in
                    guard let chosen, (try? folder.keep(chosen)) != nil else {
                        // As it was, unless there was a folder already.
                        if tray.lack == .closed { tray.isOn = false }
                        return
                    }
                    Task { await composer.openTray() }
                }
            #endif
        }
    }
}

#if targetEnvironment(macCatalyst)
    /// Asks which folder a Mac's screenshots are in. A choice there is what lets the app in, so
    /// there's no other question. It opens with the desktop, where they usually are.
    @MainActor
    final class ShotFolderPanel: NSObject, UIDocumentPickerDelegate {
        /// The system only keeps a weak reference to whom it tells.
        private static var current: ShotFolderPanel?
        private let onEnd: (URL?) -> Void

        private init(onEnd: @escaping (URL?) -> Void) { self.onEnd = onEnd }

        static func present(for composer: Composer, in shell: WebShell, onEnd: @escaping (URL?) -> Void) {
            guard var presenter = shell.webView.window?.rootViewController else { return onEnd(nil) }
            while let next = presenter.presentedViewController { presenter = next }
            let panel = ShotFolderPanel {
                composer.follow(.files, isOpen: false)
                current = nil
                onEnd($0)
            }
            current = panel
            composer.interrupt()
            composer.follow(.files, isOpen: true)
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.directoryURL = desktop
            picker.delegate = panel
            presenter.present(picker, animated: true)
        }

        /// The person's own. In the sandbox, the app's home is another one.
        private static var desktop: URL? {
            getpwuid(getuid()).flatMap { $0.pointee.pw_dir }
                .map { URL(filePath: String(cString: $0)).appending(path: "Desktop") }
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onEnd(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onEnd(nil) }
    }
#endif
