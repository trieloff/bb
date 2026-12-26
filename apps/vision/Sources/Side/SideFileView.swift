import QuickLook
import SwiftUI

/// A file as it reads best: Markdown laid out, a page live, pictures and documents
/// as the system shows them, and everything else with its lines numbered.
struct SideFileView: View {
    let shell: WebShell
    let room: SideRoom
    let tab: SideTab
    let file: SideFile
    @State private var content: SideFileContent?
    /// Whether it's to show the way it's written.
    @State private var showsSource = false

    var body: some View {
        Group {
            switch showsSource ? content?.asSource : content {
            case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .lines(let lines, _): CodeLines(lines: lines, marked: file.lines)
            case .markdown(let text):
                ScrollView { MessageTextView(text: text).padding(16) }
                    .environment(\.openURL, OpenURLAction { open($0) })
            case .page(let page): SideAgentPage(page: page)
            case .picture(let url), .document(let url): SystemPreview(file: url)
            case .failed(let reason):
                ContentUnavailableView(
                    file.isDeleted ? "Deleted" : "Can’t show this file",
                    systemImage: "doc", description: Text(reason))
            }
        }
        .modifier(SideBar(room: room, title: file.name))
        .modifier(
            SideTitleMenu(title: file.name) {
                SideTabMenu(room: room, tab: tab) {
                    if content?.asSource != nil {
                        Toggle(
                            "Source", systemImage: "chevron.left.forwardslash.chevron.right",
                            isOn: $showsSource)
                    }
                }
            })
        // A page needs the plugin that shows it.
        .task(id: file.kind == .page && room.plugins.isEmpty) { await load() }
        .modifier(ReloadsAfterWork { await load() })
        .refreshable { await load() }
        .accessibilityIdentifier("side-file")
    }

    private func load() async {
        let next = await SideFileContent.load(file, room, plugins: Set(room.plugins.keys))
        if !Task.isCancelled, next != content { content = next }
    }

    /// A link in a file starts from its folder.
    private func open(_ url: URL) -> OpenURLAction.Result {
        if let scheme = url.scheme, ["http", "https", "mailto"].contains(scheme) { return .systemAction }
        guard let link = FileLink(url.relativeString) else { return .discarded }
        if link.path.hasPrefix("/") {
            room.open(.link(link))
        } else if let path = file.neighbour(link.path) {
            room.open(.file(SideFile(place: file.place, path: path, lines: link.lines)))
        }
        return .handled
    }
}

extension SideFile {
    /// The path of another file, given from this one's folder.
    func neighbour(_ path: String) -> String? {
        var steps = (folder ?? "").split(separator: "/").map(String.init)
        for step in path.split(separator: "/") where step != "." {
            if step == ".." {
                guard steps.popLast() != nil else { return nil }
            } else {
                steps.append(String(step))
            }
        }
        guard !steps.isEmpty else { return nil }
        return (self.path.hasPrefix("/") ? "/" : "") + steps.joined(separator: "/")
    }
}

/// What there is to show of a file.
enum SideFileContent: Equatable {
    case lines([CodeLine], String)
    case markdown(MessageText)
    case page(AgentPage)
    case picture(URL)
    case document(URL)
    case failed(String)

    /// The text behind something laid out.
    var asSource: SideFileContent? {
        if case .markdown(let text) = self {
            .lines(CodeLine.lines(of: text.source), text.source)
        } else {
            nil
        }
    }

    /// More than that isn't read as text.
    private static let mostText = 3 << 20

    @MainActor
    static func load(_ file: SideFile, _ room: SideRoom, plugins: Set<String>) async -> Self {
        if file.kind == .page, plugins.contains("inline-vis"), let page = file.page { return .page(page) }
        guard let request = file.request else { return .failed("bb doesn’t say where it is.") }
        do {
            let data = try await room.send(request)
            return await read(data, of: file)
        } catch let error as ThreadBoard.RequestFailure where error.isMissing {
            return .failed("There’s no \(file.name) here.")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    @concurrent
    private static func read(_ data: Data, of file: SideFile) async -> Self {
        let kind = file.kind
        if [.markdown, .page, .code].contains(kind), data.count <= mostText,
            !data.prefix(8000).contains(0)
        {
            let text = String(decoding: data, as: UTF8.self)
            return kind == .markdown ? .markdown(MessageText(text)) : .lines(CodeLine.lines(of: text), text)
        }
        let folder = URL.temporaryDirectory.appending(path: "side/\(UUID().uuidString)")
        guard let copy = try? ThreadBoard.keep(data, as: file.name, in: folder) else {
            return .failed("There’s no room for a copy.")
        }
        return kind == .picture ? .picture(copy) : .document(copy)
    }
}

extension SideFile {
    /// The same for the plugin that shows pages.
    fileprivate var page: AgentPage? {
        switch place {
        case .workspace(_?, _, .current): .file(path, source: "workspace", height: nil)
        case .storage: .file(path, source: "thread-storage", height: nil)
        default: nil
        }
    }
}

/// A page from a file, in all the room there is.
private struct SideAgentPage: View {
    @Environment(Conversation.self) private var conversation: Conversation?
    @Environment(PageLook.self) private var look: PageLook?
    @Environment(\.colorScheme) private var colorScheme
    let page: AgentPage
    @State private var document: String?
    @State private var theme: String?
    @State private var failure: String?

    var body: some View {
        Group {
            if let document, let theme {
                AgentPageFrame(document: document, theme: theme).ignoresSafeArea(edges: .bottom)
            } else if let failure {
                ContentUnavailableView("Can’t show this file", systemImage: "macwindow", description: Text(failure))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: colorScheme) { await load() }
    }

    private func load() async {
        guard let conversation else { return failure = "The thread isn’t here yet." }
        let content = await conversation.content(of: page)
        if case .failure(let reason) = content { return failure = reason }
        guard case .page(let html, let base) = content else { return failure = "It isn’t a page." }
        await look?.refresh(conversation.pageTokens())
        let look = look?.current ?? .init(isDark: colorScheme == .dark)
        theme = await conversation.pageTheme(look.json)
        document = await conversation.pageDocument(html, base: base, look.json)
        if document == nil { failure = "The thread isn’t here yet." }
    }
}

/// The system's own view of a file: pictures, PDFs, films, sheets.
private struct SystemPreview: UIViewControllerRepresentable {
    let file: URL

    func makeCoordinator() -> Coordinator { Coordinator(file: file) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        guard context.coordinator.file != file else { return }
        context.coordinator.file = file
        controller.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var file: URL
        init(file: URL) { self.file = file }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(
            _ controller: QLPreviewController, previewItemAt index: Int
        ) -> any QLPreviewItem { file as NSURL }
    }
}
