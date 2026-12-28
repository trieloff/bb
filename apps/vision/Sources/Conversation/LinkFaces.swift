import SwiftUI

/// Something on GitHub as a card shows it: where, what, and how it stands.
struct GitHubFace: View {
    let preview: LinkPreviews.Preview
    let github: LinkPreviews.GitHub
    /// Whether the row below says how it stands.
    let hasActions: Bool
    /// The author.
    let face: UIImage?

    @ScaledMetric(relativeTo: .caption) private var faceSize = 16.0
    @ScaledMetric(relativeTo: .caption) private var dotSize = 7.0

    private var isComment: Bool { github.type == "comment" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: github.symbol)
                    .foregroundStyle(github.standing?.shade ?? .softWords)
                    .fontWeight(.medium)
                Text(github.place).layoutPriority(1)
                if let author = preview.author {
                    if preview.avatar == nil {
                        Text("·")
                    } else {
                        Circle().fill(.fill.tertiary)
                            .overlay { if let face { Image(uiImage: face).resizable().scaledToFill() } }
                            .clipShape(.circle)
                            .frame(width: faceSize, height: faceSize)
                            .padding(.leading, 3)
                    }
                    Text(author)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Text(preview.title)
                .font((isComment ? Font.footnote : .subheadline).bold())
                .lineLimit(preview.code == nil && !isComment ? 2 : 1)
                .truncationMode(preview.code == nil ? .tail : .middle)
                .fixedSize(horizontal: false, vertical: true)
            if let code = preview.code {
                CodeFace(code: code)
            } else {
                Text(preview.description ?? "")
                    .font(isComment ? .subheadline : .footnote)
                    .foregroundStyle(isComment ? .primary : .secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let labels = github.labels, !labels.isEmpty { names(of: labels) }
            facts
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.top, 10)
        .padding(.bottom, hasActions ? 0 : 10)
    }

    private func names(of labels: [LinkPreviews.GitHub.Label]) -> some View {
        HStack(spacing: 8) {
            ForEach(labels.prefix(3), id: \.self) { label in
                HStack(spacing: 4) {
                    Circle().fill(Color(code: "#\(label.color)") ?? .secondary).frame(width: dotSize, height: dotSize)
                    Text(label.name)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// As much of them as there's room for.
    private var facts: some View {
        ViewThatFits(in: .horizontal) {
            facts(.all)
            facts(.some)
            facts(.few)
        }
    }

    private enum Share { case all, some, few }

    @ViewBuilder private func facts(_ share: Share) -> some View {
        let state = hasActions || isComment ? nil : github.standing
        let lines = github.additions.flatMap { added in github.deletions.map { (added, $0) } }
        let comments = github.comments ?? 0
        let isDated = isComment || ["commit", "release"].contains(github.type)
        let date = isDated ? preview.published?.formatted(date: .abbreviated, time: .omitted) : nil
        if date != nil || state != nil || github.checks != nil || lines != nil || github.stars != nil || comments > 0 {
            HStack(spacing: 9) {
                if let state { Text(state.word).fontWeight(.medium).foregroundStyle(state.shade) }
                if let time = github.time { Text(time) }
                if let word = github.checksWord {
                    HStack(spacing: 3) {
                        Image(systemName: github.checksSymbol)
                        if share == .all { Text(word) }
                    }
                    .foregroundStyle(github.checksShade)
                }
                if let (added, removed) = lines {
                    HStack(spacing: 4) {
                        Text("+\(added.short)").foregroundStyle(Shade.pullOpen)
                        Text("−\(removed.short)").foregroundStyle(Shade.alarming)
                    }
                    .monospacedDigit()
                }
                if let stars = github.stars { fact(stars, "star") }
                if comments > 0, share != .few { fact(comments, "text.bubble") }
                if let date, share != .few || github.checks == nil { Text(date) }
                if github.type == "repository", let language = preview.detail { Text(language) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func fact(_ count: Int, _ symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(count.short).monospacedDigit()
        }
    }
}

extension Int {
    fileprivate var short: String { formatted(.number.notation(.compactName)) }
}

extension LinkPreviews.GitHub.State {
    var shade: Shade {
        switch self {
        case .open, .success: .pullOpen
        case .merged, .completed: .pullMerged
        case .closed, .failure: .alarming
        case .running, .queued: .asking
        case .draft, .notPlanned, .cancelled, .skipped: .pullDraft
        }
    }
}

extension LinkPreviews.GitHub {
    fileprivate var symbol: String {
        switch type {
        case "pull": (pull ?? .open).symbol
        case "issue":
            switch standing {
            case .completed: "checkmark.circle"
            case .notPlanned: "slash.circle"
            default: "smallcircle.filled.circle"
            }
        case "comment": "text.bubble"
        case "commit": "arrow.triangle.branch"
        case "release": "tag"
        case "repository": "book.closed"
        case "file": "doc.text"
        default:
            switch standing {
            case .success: "checkmark.circle.fill"
            case .failure: "xmark.circle.fill"
            case .running, .queued: "clock"
            default: "slash.circle"
            }
        }
    }

    fileprivate var checksSymbol: String {
        switch checks {
        case "success": "checkmark"
        case "failure": "xmark"
        default: "clock"
        }
    }

    fileprivate var checksShade: Shade {
        switch checks {
        case "success": .pullOpen
        case "failure": .alarming
        default: .asking
        }
    }
}

/// A few lines of code, as many as there's room for.
struct CodeFace: View {
    let code: LinkPreviews.Code
    @State private var coloured: (of: LinkPreviews.Code, lines: [AttributedString])?

    private var lines: [AttributedString] {
        if let coloured, coloured.of == code { return coloured.lines }
        return code.lines.map { AttributedString($0.isEmpty ? " " : $0) }
    }

    var body: some View {
        let lines = lines
        Color.clear.overlay(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 8) {
                if let from = code.from {
                    VStack(alignment: .trailing, spacing: 2) {
                        ForEach(lines.indices, id: \.self) { Text(String(from + $0)) }
                    }
                    .foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(lines.indices, id: \.self) { Text(lines[$0]) }
                }
            }
            .font(.code(.caption))
            .fixedSize()
            .padding(8)
        }
        .clipped()
        .background(.fill.quaternary, in: .rect(cornerRadius: 7))
        .clipShape(.rect(cornerRadius: 7))
        .task(id: code) {
            let runs = await CodeReader.shared.runs(ofEach: code.lines, code.path ?? "")
            guard !Task.isCancelled, runs.count == code.lines.count else { return }
            coloured = (code, zip(code.lines, runs).map { $0.isEmpty ? AttributedString(" ") : $0.coloured($1) })
        }
    }
}

/// What someone wrote on X, as it reads there.
struct PostFace: View {
    let preview: LinkPreviews.Preview
    let post: LinkPreviews.Post
    let face, sign, picture: UIImage?
    /// Whether it has a place for one, and whether there's none after all.
    let hasPhoto, isVideo, isMissing: Bool
    @ScaledMetric(relativeTo: .subheadline) private var faceSize = 34.0
    @ScaledMetric(relativeTo: .subheadline) private var signSize = 16.0

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                portrait
                VStack(alignment: .leading, spacing: 0) {
                    Text(post.name).font(.subheadline.bold())
                    if let handle = post.handle { Text(handle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if let sign {
                    Image(uiImage: sign).resizable().scaledToFit().frame(width: signSize, height: signSize)
                        .clipShape(.rect(cornerRadius: 3))
                }
            }
            .lineLimit(1)
            if !post.text.isEmpty {
                // Room is short, so paragraphs only begin a new line.
                Text(post.text.replacing(/\n\s*\n/, with: "\n"))
                    .font(.subheadline)
                    .lineLimit(hasPhoto ? 2 : nil)
                    .frame(maxHeight: hasPhoto ? nil : .infinity, alignment: .topLeading)
            }
            if let quote = post.quote, !hasPhoto {
                VStack(alignment: .leading, spacing: 1) {
                    Text(quote.name).fontWeight(.semibold).lineLimit(1)
                    Text(quote.text).foregroundStyle(.secondary).lineLimit(2)
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5) }
            }
            if hasPhoto {
                Rectangle().fill(.fill.tertiary)
                    .overlay {
                        if let picture {
                            Image(uiImage: picture).resizable().scaledToFill()
                                .overlay {
                                    if isVideo {
                                        Image(systemName: "play.circle.fill")
                                            .font(.largeTitle)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.55))
                                    }
                                }
                        } else if isMissing {
                            Image(systemName: post.media == "video" ? "video" : "photo")
                                .font(.title).fontWeight(.light).foregroundStyle(.tertiary)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.separator, lineWidth: 0.5) }
            } else if !footnote.isEmpty {
                Text(footnote).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var footnote: String {
        [post.mediaWord, preview.published?.formatted(date: .abbreviated, time: .omitted)].compactMap(\.self)
            .joined(separator: " · ")
    }

    /// Without a picture, the first letter.
    private var portrait: some View {
        Circle().fill(.fill.tertiary)
            .overlay {
                if let face {
                    Image(uiImage: face).resizable().scaledToFill()
                } else {
                    Text(post.name.prefix(1).uppercased()).font(.subheadline.bold()).foregroundStyle(.secondary)
                }
            }
            .clipShape(.circle)
            .frame(width: faceSize, height: faceSize)
    }
}
