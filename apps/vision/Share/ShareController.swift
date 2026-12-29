import SwiftUI

/// Another app's share sheet with DoubbleVision chosen in it.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        preferredContentSize = CGSize(width: 480, height: 620)
        let host = UIHostingController(
            rootView: ShareRoot(items: extensionContext?.inputItems as? [NSExtensionItem] ?? []) {
                [weak self] isSent in self?.finish(isSent)
            }
            // An extension doesn't take it from the assets by itself.
            .tint(Color("AccentColor")))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func finish(_ isSent: Bool) {
        if isSent {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }
}

private struct ShareRoot: View {
    let items: [NSExtensionItem]
    let onEnd: (_ isSent: Bool) -> Void
    @State private var desk: SharingDesk?
    @State private var problem: String?

    var body: some View {
        if let desk {
            SharingScreen(desk: desk) { onEnd($0 != nil) }
        } else {
            NavigationStack {
                Group {
                    if let problem {
                        ContentUnavailableView(problem, systemImage: "square.and.arrow.up")
                    } else {
                        ProgressView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { onEnd(false) }
                    }
                }
            }
            .task { await read() }
        }
    }

    private func read() async {
        do {
            let server = SharingServer(try ServerLink.current())
            let items = await SharedItems(items)
            guard !items.isEmpty else {
                problem = "Nothing to send"
                return
            }
            desk = SharingDesk(items.matter, files: items.files, server: server)
        } catch {
            problem = "Open DoubbleVision first"
        }
    }
}
