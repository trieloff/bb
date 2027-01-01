import SwiftUI

/// What there is to see of a page: its picture, or how it stands on GitHub, or who said
/// what on X. In a link's card and in that of a call.
struct LinkFace: View {
    /// Of a call it has less room, and may know what the agent did there.
    struct Call: Equatable {
        /// As the output has it, if nothing better is known.
        let title: String?
        /// What the agent wanted to know.
        let asked: String?
    }

    @Environment(Conversation.self) private var conversation
    @Environment(\.displayScale) private var displayScale
    let url: URL
    /// All it has, of which the picture takes its share.
    let height: Double
    /// How wide a picture is wanted.
    let side: Double
    var call: Call?
    @State private var picture: UIImage?
    @State private var sign: UIImage?
    @State private var face: UIImage?
    @State private var isVideo = false
    /// Whether it began with a place for a picture. It keeps that while it's there, so
    /// its words stay where they are when there's none after all.
    @State private var isHeld = false

    static let pictureShare = 0.52
    /// Of a site's icon where there's no picture.
    private static let iconSide = 48.0

    private var previews: LinkPreviews { conversation.session.links }
    private var preview: LinkPreviews.Preview? { previews.preview(of: url) }
    private var isWholePull: Bool { PullRequestLink(url)?.isOnlyPart == false }

    /// What a pull request is about matters more than the picture GitHub makes of it.
    private var hasPicture: Bool {
        guard let preview, !isWholePull, preview.github == nil else { return false }
        // A post's words need all the room there is in a call.
        if call != nil, preview.post != nil { return false }
        return preview.image != nil || isHeld || previews.isPictured(preview, url)
            || previews.hasPhoto(preview, url)
    }

    var body: some View {
        Group {
            if let preview, let post = preview.post {
                PostFace(
                    preview: preview, post: post, face: face, sign: sign, picture: picture,
                    hasPhoto: hasPicture, isVideo: isVideo, isMissing: previews.blanks.contains(url))
            } else if let preview, let github = preview.github {
                GitHubFace(preview: preview, github: github, hasActions: isWholePull && call == nil, face: face)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if hasPicture { image }
                    words
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: preview) {
            guard let preview else { return }
            async let sign = preview.github == nil ? image(preview.favicon, fitting: Self.iconSide * displayScale) : nil
            async let face = image(preview.avatar, fitting: 34 * displayScale)
            if hasPicture { isHeld = true }
            async let shown = pictures(of: preview, fitting: side * displayScale)
            self.sign = await sign
            self.face = await face
            (picture, isVideo) = await (shown.picture, shown.isVideo)
            if let face = await shown.face { self.face = face }
        }
    }

    /// The one it shows, and that of who wrote it if it comes along.
    private func pictures(
        of preview: LinkPreviews.Preview, fitting side: Double
    ) async -> (picture: UIImage?, face: UIImage?, isVideo: Bool) {
        guard hasPicture else { return (nil, nil, false) }
        if preview.image != nil { return (await image(preview.image?.src, fitting: side), nil, false) }
        if preview.post == nil { return (await previews.picture(ofPage: url), nil, false) }
        let shot = await previews.pictures(ofPost: url)
        return (shot?.photo, shot?.face, shot?.isVideo == true)
    }

    private func image(_ source: String?, fitting side: Double) async -> UIImage? {
        guard let source else { return nil }
        return await previews.image(source, fitting: side, conversation.session)
    }

    private var image: some View {
        let isBlank = picture == nil && previews.blanks.contains(url)
        return Rectangle().fill(.fill.tertiary)
            .opacity(isBlank ? 0 : 1)
            .overlay(alignment: preview?.isPage == true ? .top : .center) {
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
            }
            .overlay {
                if isBlank { siteSign.transition(.opacity) }
            }
            .animation(.swap, value: isBlank)
            .lightbox(picture, from: preview?.isPage == true ? .top : .center)
            .environment(\.boxCorners, .init(topLeading: GalleryCard.corner, topTrailing: GalleryCard.corner))
            .frame(height: height * Self.pictureShare)
            .clipped()
    }

    /// A page nobody sees without signing in is still one of its site.
    @ViewBuilder private var siteSign: some View {
        if let sign {
            // Small ones would be a blur.
            let side = min(max(sign.size.width * sign.scale / displayScale, Self.iconSide * 0.6), Self.iconSide)
            Image(uiImage: sign).resizable().interpolation(.high).scaledToFit()
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: side * 0.22))
        } else {
            Image(systemName: "globe").font(.largeTitle).fontWeight(.light).foregroundStyle(.tertiary)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: call == nil ? 4 : 2) {
            HStack(spacing: 6) {
                if let sign {
                    Image(uiImage: sign).resizable().scaledToFit().frame(width: 16, height: 16)
                        .clipShape(.rect(cornerRadius: 3))
                } else {
                    Image(systemName: "globe").imageScale(.small)
                }
                Text(previews.site(of: url))
            }
            .font(.caption)
            .foregroundStyle(Shade.softWords)
            .lineLimit(1)
            Text(previews.title(of: url, or: call?.title))
                .font(.subheadline.bold())
                .lineLimit(!hasPicture ? 3 : call?.asked == nil ? 2 : 1)
            if let asked = call?.asked {
                Text(asked).font(.footnote).lineLimit(hasPicture ? 1 : 4)
            } else if let description = preview?.description, call == nil || !hasPicture {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(Shade.softWords)
                    .lineLimit(preview?.code == nil ? nil : 3)
            }
            if let code = preview?.code { CodeFace(code: code) }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, call == nil ? 10 : 7)
    }
}

extension LinkPreviews {
    func preview(of url: URL) -> Preview? {
        if case .preview(let preview) = answers[url] { preview } else { nil }
    }

    /// Of a page without one, the end of its address.
    func title(of url: URL, or known: String? = nil) -> String {
        if let preview = preview(of: url) { return preview.title }
        if let known { return known }
        let path = url.path(percentEncoded: false)
        let pull = PullRequestLink(url).flatMap { $0.isOnlyPart ? nil : $0 }
        return pull?.name ?? (path.count > 1 ? path : url.host() ?? url.absoluteString)
    }

    func site(of url: URL) -> String {
        let preview = preview(of: url)
        let domain = preview?.domain ?? url.host()?.replacing(/^www\./, with: "") ?? ""
        return [preview?.siteName ?? domain, preview?.detail].compactMap(\.self).joined(separator: " · ")
    }

    /// What its card says to someone who listens.
    func sentence(of url: URL, or known: String? = nil) -> String {
        guard let preview = preview(of: url) else { return title(of: url, or: known) }
        if let post = preview.post { return post.sentence }
        if let github = preview.github { return github.sentence(preview.title, by: preview.author) }
        return [preview.title, site(of: url), preview.description].compactMap(\.self).joined(separator: ", ")
    }
}

/// Something on GitHub as a card shows it: where, what, and how it stands.
struct GitHubFace: View {
    @Environment(AppModel.self) private var model
    let preview: LinkPreviews.Preview
    let github: LinkPreviews.GitHub
    /// Whether the row below says how it stands.
    let hasActions: Bool
    /// The author.
    let face: UIImage?

    @ScaledMetric(relativeTo: .caption) private var faceSize = 16.0
    @ScaledMetric(relativeTo: .caption) private var dotSize = 7.0

    /// The board says how many checks there are, and a card doesn't.
    private var known: PullRequest? {
        model.board.pullRequests.values.first {
            $0.number == github.number && PullRequestLink($0.url)?.repository == github.repo
        }
    }

    private var isComment: Bool { github.type == "comment" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if github.standing == .running {
                    ProgressRing(sign: .running)
                } else {
                    Image(sign: github.symbol)
                        .foregroundStyle(github.shade ?? .softWords)
                        .fontWeight(.medium)
                }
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
            .foregroundStyle(Shade.softWords)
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
                    .foregroundStyle(isComment ? Shade.words : .softWords)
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
        .foregroundStyle(Shade.softWords)
        .lineLimit(1)
    }

    /// As much of them as there's room for.
    private var facts: some View {
        ViewThatFits(in: .horizontal) {
            facts(isShort: false)
            facts(isShort: true)
        }
    }

    @ViewBuilder private func facts(isShort: Bool) -> some View {
        let word = hasActions || isComment ? nil : github.word
        let lines = github.additions.flatMap { added in github.deletions.map { (added, $0) } }
        let comments = github.comments ?? 0
        let isDated = isComment || ["commit", "release"].contains(github.type)
        let date = isDated ? preview.published?.formatted(date: .abbreviated, time: .omitted) : nil
        if date != nil || word != nil || github.checksSign != nil || lines != nil || github.stars != nil || comments > 0 {
            HStack(spacing: 9) {
                if let word { Text(word).fontWeight(.medium).foregroundStyle(github.shade ?? .softWords) }
                if let time = github.time { Text(time) }
                if let checks = github.checksSign { ChecksBadge(sign: checks, progress: checks == .running ? known?.checksProgress : nil) }
                if let (added, removed) = lines {
                    HStack(spacing: 4) {
                        Text("+\(added.short)").foregroundStyle(Shade.pullOpen)
                        Text("−\(removed.short)").foregroundStyle(Shade.alarming)
                    }
                    .monospacedDigit()
                }
                if let stars = github.stars { fact(stars, "star") }
                if comments > 0, !isShort { fact(comments, "text.bubble") }
                if let date, !isShort || github.checksSign == nil { Text(date) }
                if github.type == "repository", let language = preview.detail { Text(language) }
            }
            .font(.caption)
            .foregroundStyle(Shade.softWords)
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
        case .open: .pullOpen
        case .success: ChecksSign.passed.shade
        case .merged, .completed: .pullMerged
        case .closed: .alarming
        case .failure: ChecksSign.failed.shade
        case .running, .queued: .checksRunning
        case .draft, .notPlanned, .cancelled, .skipped: .pullDraft
        }
    }
}

extension LinkPreviews.GitHub {
    fileprivate var symbol: String {
        switch type {
        case "pull": (sign ?? .pull).symbol
        case "issue": (sign ?? .issue).symbol
        case "comment": "text.bubble"
        case "commit": "arrow.trianglehead.branch"
        case "release": "tag"
        case "repository": "book.closed"
        case "file": "text.document"
        default:
            switch standing {
            case .success: ChecksSign.passed.symbol
            case .failure: ChecksSign.failed.symbol
            case .queued: "ellipsis"
            default: "slash.circle"
            }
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
                    .foregroundStyle(Shade.softWords)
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
                    if let handle = post.handle { Text(handle).font(.caption).foregroundStyle(Shade.softWords) }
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
                    Text(quote.text).foregroundStyle(Shade.softWords).lineLimit(2)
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
                        } else if isMissing {
                            Image(systemName: post.media == "video" ? "video" : "photo")
                                .font(.title).fontWeight(.light).foregroundStyle(.tertiary)
                        }
                    }
                    .lightbox(picture)
                    .boxCorners(9)
                    .overlay {
                        if isVideo, picture != nil {
                            Image(systemName: "play.circle.fill")
                                .font(.largeTitle)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.55))
                                .inFront()
                        }
                    }
                    .clipShape(.rect(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.separator, lineWidth: 0.5) }
            } else if !footnote.isEmpty {
                Text(footnote).font(.caption).foregroundStyle(Shade.softWords).lineLimit(1)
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
                    Text(post.name.prefix(1).uppercased()).font(.subheadline.bold()).foregroundStyle(Shade.softWords)
                }
            }
            .clipShape(.circle)
            .frame(width: faceSize, height: faceSize)
    }
}
