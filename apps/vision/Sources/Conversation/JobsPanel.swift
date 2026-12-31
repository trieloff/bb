import SwiftUI

/// What runs in the background, each as a little terminal with the last it printed.
/// It's as high as they need.
struct JobsPanel: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dismiss) private var dismiss
    let works: [ActiveWork]
    @State private var height = 160.0

    /// On an iPhone it's a sheet, with something to pull it by.
    private var hasGrabber: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    #if os(visionOS)
        private static let most = 620.0
    #else
        private static let most = 480.0
    #endif

    var body: some View {
        let jobs = works.filter { $0.id == .jobs }.flatMap(\.items)
        let workflows = works.filter { $0.id == .workflows }.flatMap(\.items)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(jobs) { JobTerminal(job: $0, lines: jobs.count == 1 ? 3 : 2) }
                ForEach(workflows) { WorkItem(item: $0).padding(8) }
                if let failure = conversation.stopFailure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 8)
                }
            }
            .padding(12)
            .padding(.top, hasGrabber ? 12 : 0)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        #if os(visionOS)
            .frame(width: 480, height: min(height, Self.most))
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 388, idealHeight: min(height, Self.most))
            .presentationDetents([.height(min(height, Self.most)), .large])
            .presentationDragIndicator(.visible)
        #endif
        .accessibilityAction(.escape) { dismiss() }
        .onChange(of: works.isEmpty) { _, isOver in
            if isOver { dismiss() }
        }
    }
}

private struct JobTerminal: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sendingShell) private var shell
    let job: ActiveWork.Item
    /// How many of its last lines are shown.
    let lines: Int
    @State private var read: TerminalText?

    private static let pause = Duration.seconds(2)

    var body: some View {
        let output = output
        VStack(spacing: 0) {
            bar(output?.lines.last)
            let lines = output?.lines ?? []
            if !lines.isEmpty || !job.notes.isEmpty { screen(lines) }
        }
        .background(TerminalText.Paper.color)
        .clipShape(GalleryCard.shape)
        .overlay { GalleryCard.shape.strokeBorder(TerminalText.Paper.edge, lineWidth: 0.5) }
        .environment(\.colorScheme, .dark)
        .contentShape(.contextMenuPreview, GalleryCard.shape)
        .contextMenu {
            PassingItems(parcel: Parcel("\(title)\n\n\(end)", in: conversation), shell: shell) {
                shell?.openPill = nil
            }
        }
        .task(id: job.outputPath) {
            guard let path = job.outputPath else { return }
            while !Task.isCancelled {
                // What was read last stays if it can't be had for once.
                if let text = try? await conversation.outputEnd(of: path), !Task.isCancelled {
                    read = TerminalText(output: text)
                }
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    /// What to pass on of it.
    private var end: String { TerminalText((all?.lines ?? []).suffix(40)).plain }

    /// What it printed. A script comes with the end of that, and never with its source.
    private var all: TerminalText? {
        if case .code(let text)? = job.bodies.first { TerminalText(output: text) } else { read }
    }

    /// The last lines that say something.
    private var output: TerminalText? {
        guard let all else { return nil }
        return TerminalText(
            all.lines.filter { line in
                line.pieces.contains { !$0.text.allSatisfy(\.isWhitespace) }
            }
            .suffix(lines)
        ).colouringJSON
    }

    private var title: String { job.title.map(model.board.told) ?? "" }

    private func bar(_ last: TerminalText.Line?) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Text(title.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                    .font(job.isCommand ? .code(.caption) : .footnote.weight(.medium))
                    .learnsNames(in: job.title)
                Spacer(minLength: 0)
                if let start = job.start {
                    Text(start, style: .timer)
                        .font(.footnote)
                        .monospacedDigit()
                        // The panel's glass would make `secondary` too faint.
                        .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.65))
                        .fixedSize()
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(spoken(last))
            if let id = job.stopId { stop(id) }
        }
        .padding(.leading, GalleryCard.margin)
        .padding(.trailing, job.stopId == nil ? GalleryCard.margin : 0)
        .frame(minHeight: 44)
        .background(TerminalText.Paper.bar)
    }

    private func spoken(_ last: TerminalText.Line?) -> String {
        [
            job.start.map { "since \($0.when(from: .now, in: .sentence))" },
            last.map { $0.pieces.map(\.text).joined() } ?? job.notes.last,
        ]
        .compactMap { $0 }.joined(separator: ", ")
    }

    private func stop(_ id: String) -> some View {
        let isStopping = conversation.stopping.contains(id)
        return Button {
            Task { await conversation.stopBackground(id) }
        } label: {
            Group {
                if isStopping {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "stop.fill").font(.caption2)
                }
            }
            .frame(width: 28, height: 28)
            .background(.white.opacity(0.14), in: .circle)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .lightsUp(in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(isStopping)
        .accessibilityLabel("Stop \(title)")
    }

    private func screen(_ lines: [TerminalText.Line]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(job.notes, id: \.self) { note in
                Text(model.board.told(note)).foregroundStyle(Shade.softWords).learnsNames(in: note)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(TerminalText([line]).attributed(strong: .code(.caption, isStrong: true)))
                    .opacity(index == lines.count - 1 ? 1 : 0.6)
            }
        }
        .font(.code(.caption))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 12)
        .accessibilityHidden(true)
    }
}

extension Conversation {
    /// The end of what a job has printed so far, from the file on the thread's machine.
    func outputEnd(of path: String) async throws -> String {
        let request = ThreadBoard.Request(
            method: "GET", path: "threads/\(threadID)/host-files/\(path.trimmingPrefix("/"))",
            range: "bytes=-\(Self.outputEnd)")
        do {
            let data = try await ThreadBoard.send(request, session)
            return Self.wholeLines(data)
        } catch let failure as ThreadBoard.RequestFailure where failure.status == 416 {
            // There's no end of a file that's still empty.
            return ""
        }
    }

    nonisolated static let outputEnd = 8192

    /// Without the line that was cut off at the beginning.
    nonisolated static func wholeLines(_ data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self)
        guard data.count >= outputEnd, let end = text.firstIndex(where: \.isNewline) else { return text }
        let rest = text[text.index(after: end)...]
        return rest.isEmpty ? text : String(rest)
    }
}
