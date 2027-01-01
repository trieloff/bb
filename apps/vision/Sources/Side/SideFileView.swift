import QuickLook
import SwiftUI

/// A file as it reads best: Markdown laid out, a page live, a picture whole, documents as
/// the system shows them, and everything else with its lines numbered.
struct SideFileView: View {
    let shell: WebShell
    let room: SideRoom
    let tab: SideTab
    let file: SideFile
    @State private var content: SideFileContent?
    /// Whether it's to show the way it's written.
    @State private var showsSource: Bool
    /// The one a link in the file leads to.
    @State private var heading: String?

    init(shell: WebShell, room: SideRoom, tab: SideTab, file: SideFile) {
        (self.shell, self.room, self.tab, self.file) = (shell, room, tab, file)
        // Only what's written has lines.
        _showsSource = State(initialValue: file.lines != nil)
    }

    var body: some View {
        Group {
            switch showsSource ? content?.source.map(SideFileContent.text) ?? content : content {
            case nil: PatientProgress().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .text(let text): SideFileText(text: text, file: file)
            case .markdown(let text): MarkdownDocument(text: text, heading: $heading)
            case .page(let html): SideFilePage(html: html, file: file, room: room)
            case .surface(let text):
                SurfaceDocument(source: text, file: file, threadID: room.thread.threadID, profile: shell.profile)
            case .diagram(let dot):
                DiagramDocument(
                    dot: dot, path: file.path, threadID: room.thread.threadID, profile: shell.profile
                ) { SideFileText(text: dot, file: file) }
            case .picture(let url): SidePicture(room: room, file: file, copy: url)
            case .document(let url): SystemPreview(file: url)
            case .failed(let reason):
                ContentUnavailableView(
                    file.isDeleted ? "Deleted" : "Can’t show this file",
                    systemImage: "document", description: Text(reason))
            }
        }
        .environment(\.openURL, OpenURLAction { open($0) })
        .modifier(SideBar(room: room, title: file.name))
        .modifier(
            SideTitleMenu(title: file.name) {
                SideTabMenu(room: room, tab: tab) {
                    if content?.source != nil {
                        Toggle(
                            "Source", systemImage: "chevron.left.forwardslash.chevron.right",
                            isOn: $showsSource)
                    }
                }
            })
        .toolbar {
            if case .diagram? = content {
                ToolbarItem(placement: .topBarTrailing) {
                    Toggle("Source", systemImage: "chevron.left.forwardslash.chevron.right", isOn: $showsSource)
                        .accessibilityIdentifier("diagram-source")
                }
            }
        }
        .task { await load() }
        .modifier(ReloadsAfterWork { await load() })
        .refreshedByPulling { await load() }
        .accessibilityIdentifier("side-file")
    }

    private func load() async {
        let next = await SideFileContent.load(file, room)
        if !Task.isCancelled, next != content { content = next }
    }

    /// A link in a file starts from its folder.
    private func open(_ url: URL) -> OpenURLAction.Result {
        if let scheme = url.scheme, ["http", "https", "mailto"].contains(scheme) { return .systemAction }
        if url.scheme == PageFiles.scheme {
            room.open(.file(file.other(url.path(percentEncoded: false))))
            return .handled
        }
        if url.scheme == nil, url.path().isEmpty, let name = url.fragment(percentEncoded: false) {
            heading = name
            return .handled
        }
        guard let link = FileLink(url.relativeString) else { return .discarded }
        if link.path.hasPrefix("/") {
            room.open(.link(link))
        } else if let path = file.neighbour(link.path) {
            room.open(.file(file.other(path, link.lines)))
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

    /// Another file of the same place.
    func other(_ path: String, _ lines: ClosedRange<Int>? = nil) -> SideFile {
        let path = path.trimmingPrefix("/")
        return SideFile(
            place: place, path: (self.path.hasPrefix("/") ? "/" : "") + path, lines: lines)
    }

    /// Where the conversation finds a picture that's in this file.
    func picture(_ address: String) -> String {
        if case .attachment = place { return address }
        guard !address.contains(/^(?:[A-Za-z][\w+.\-]*:|\/\/)/) else { return address }
        let path = String(address.prefix { $0 != "?" && $0 != "#" })
        guard let path = path.hasPrefix("/") ? path : neighbour(path), let request = other(path).request
        else { return address }
        return Conversation.onServer + request.path
    }
}

/// What there is to show of a file.
enum SideFileContent: Equatable {
    case text(String)
    case markdown(MessageText)
    case page(String)
    case surface(String)
    case diagram(String)
    case picture(URL)
    case document(URL)
    case failed(String)

    /// The text behind something laid out.
    var source: String? {
        switch self {
        case .markdown(let text): text.source
        case .page(let text), .surface(let text), .diagram(let text): text
        default: nil
        }
    }

    /// More than that isn't read as text.
    private static let mostText = 3 << 20

    @MainActor
    static func load(_ file: SideFile, _ room: SideRoom) async -> Self {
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
        if [.markdown, .page, .surface, .diagram, .code].contains(kind), data.count <= mostText,
            !data.prefix(8000).contains(0)
        {
            let text = String(decoding: data, as: UTF8.self)
            return switch kind {
            case .markdown: .markdown(MessageText(file: text, picture: file.picture))
            case .page: .page(text)
            case .surface: .surface(text)
            case .diagram: .diagram(text)
            default: .text(text)
            }
        }
        let folder = URL.temporaryDirectory.appending(path: "side/\(UUID().uuidString)")
        guard let copy = try? ThreadBoard.keep(data, as: file.name, in: folder) else {
            return .failed("There’s no room for a copy.")
        }
        return kind == .picture ? .picture(copy) : .document(copy)
    }
}

/// A file the way it's written.
private struct SideFileText: View {
    let text: String
    let file: SideFile
    @State private var lines: [CodeLine]?

    var body: some View {
        ZStack {
            if let lines { CodeLines(lines: lines, name: file.name, marked: file.lines) } else { Color.clear }
        }
        .task(id: text) {
            let lines = await Self.lines(of: text)
            if !Task.isCancelled { self.lines = lines }
        }
    }

    @concurrent
    private static func lines(of text: String) async -> [CodeLine] { CodeLine.lines(of: text) }
}

/// A page from a file, in all the room there is.
private struct SideFilePage: View {
    @Environment(PageLook.self) private var look: PageLook?
    @Environment(\.colorScheme) private var colorScheme
    let html: String
    @State private var files: PageFiles
    @State private var page: CodeReader.Page?

    init(html: String, file: SideFile, room: SideRoom) {
        self.html = html
        _files = State(
            initialValue: PageFiles(folder: file.folder ?? "", page: file.name) { path in
                guard let request = file.other(path).request else { throw URLError(.badURL) }
                return try await room.send(request)
            } readPart: { path, range in
                guard var request = file.other(path).request else { throw URLError(.badURL) }
                request.range = range
                return try await room.sendPart?(request)
            })
    }

    private struct Need: Equatable {
        let html: String
        let isDark: Bool
    }

    var body: some View {
        ZStack {
            if let page {
                AgentPageFrame(document: page.document, theme: page.theme, files: files)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                PatientProgress().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: Need(html: html, isDark: colorScheme == .dark)) {
            await look?.refresh(CodeReader.shared.pageTokens)
            let look = look?.current ?? .init(isDark: colorScheme == .dark)
            let page = await CodeReader.shared.page(html, base: files.base, look)
            if !Task.isCancelled { self.page = page ?? .init(document: html, theme: "null") }
        }
    }
}

/// A picture from a file. A tap opens it as large as the window, with the other pictures
/// that are open beside the thread.
private struct SidePicture: View {
    let room: SideRoom
    let file: SideFile
    let copy: URL
    @State private var show = PictureShow()
    @State private var look: UIImage?

    var body: some View {
        Button { open() } label: {
            ZStack {
                if let look {
                    Image(uiImage: look).resizable().scaledToFit()
                        .frame(maxWidth: max(240, look.size.width * 2))
                        .clipShape(.rect(cornerRadius: 14))
                        .grows(slide(file).id)
                } else {
                    PatientProgress()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opensPictures(in: show)
        .accessibilityLabel(file.name)
        .accessibilityHint("Opens it large")
        .accessibilityIdentifier("side-picture")
        .task(id: copy) { look = await PictureReader.image(in: copy, fitting: 1600) }
    }

    private func slide(_ file: SideFile) -> PictureShow.Slide {
        .init(place: "side", source: file.request?.path ?? file.path, label: file.name)
    }

    private func open() {
        let open = room.tabs.listed.compactMap { tab -> SideFile? in
            if case .file(let file) = tab.content, file.kind == .picture, file.request != nil { file } else { nil }
        }
        let files = Dictionary((open + [file]).map { (slide($0).id.source, $0) }) { first, _ in first }
        var slides = open.map(slide)
        if !slides.contains(where: { $0.id == slide(file).id }) { slides.append(slide(file)) }
        show.open(slide(file).id, among: slides, look: look) { [room] source, _ in
            guard let file = files[source] else { return .gone }
            if case .picture(let copy) = await SideFileContent.load(file, room) { return .there(copy, shape: 1) }
            return .gone
        }
    }
}

/// The system's own view of a file: PDFs, films, sheets.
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
