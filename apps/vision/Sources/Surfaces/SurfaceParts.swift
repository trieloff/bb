import A2UICore
import SwiftUI

/// One part of a surface, with what's in it.
struct SurfaceNode: View {
    @Environment(\.surfaceDepth) private var depth
    let node: Node

    /// Parts can be within one another as often as there are parts, but not the views.
    private static let deepest = 40

    var body: some View {
        // Those that aren't there are told of once, below it all.
        if node.state == .resolved, depth < Self.deepest {
            part
                .modifier(SurfaceSpeech(node: node))
                .environment(\.surfaceDepth, depth + 1)
        }
    }

    @ViewBuilder
    private var part: some View {
        switch node.type {
        case "Column": SurfaceColumn(node: node)
        case "Row": SurfaceRowPart(node: node)
        case "List": SurfaceList(node: node)
        case "Card": SurfaceCard(node: node)
        case "Tabs": SurfaceTabs(node: node)
        case "Modal": SurfaceModal(node: node)
        case "Divider": Divider()
        case "Text": SurfaceWords(node: node)
        case "Image": SurfacePicture(node: node)
        case "Compare": SurfaceCompare(node: node)
        case "Icon": SurfaceIcon(node: node)
        case "Video", "AudioPlayer": SurfaceRecording(node: node)
        case "Table": SurfaceTable(node: node)
        case "Chart": SurfaceChart(node: node)
        case "Badge": SurfaceBadge(node: node)
        case "Button": SurfaceButton(node: node)
        case "TextField": SurfaceTextField(node: node)
        case "CheckBox": SurfaceCheckBox(node: node)
        case "ChoicePicker": SurfaceChoices(node: node)
        case "Slider": SurfaceSlider(node: node)
        case "DateTimeInput": SurfaceDatePicker(node: node)
        default: EmptyView()
        }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var surfaceDepth = 0
    /// Whether a card is to be as high as those beside it.
    @Entry fileprivate var fillsRow = false
    /// Opens the sheet that a part leads to.
    @Entry fileprivate var opensSheet: SheetOpener?
}

private struct SheetOpener: Equatable {
    let id: UUID
    let open: () -> Void
    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
}

/// What VoiceOver says instead, if the agent wrote that.
private struct SurfaceSpeech: ViewModifier {
    let node: Node

    func body(content: Content) -> some View {
        if let own = node.explicitAccessibilityAttributes {
            if own.hidden == true {
                content.accessibilityHidden(true)
            } else if let label = own.label {
                content
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(label)
                    .accessibilityHint(own.description ?? "")
            } else {
                content
            }
        } else {
            content
        }
    }
}

// MARK: - What holds others

enum SurfaceSpace {
    static let part = 10.0
}

private struct SurfaceColumn: View {
    let node: Node

    private var alignment: HorizontalAlignment {
        switch node.string(for: "align") {
        case "center": .center
        case "end": .trailing
        default: .leading
        }
    }

    var body: some View {
        VStack(alignment: alignment, spacing: SurfaceSpace.part) {
            ForEach(node.children(for: "children"), id: \.identity) { SurfaceNode(node: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .init(horizontal: alignment, vertical: .top))
        .environment(\.fillsRow, false)
    }
}

private struct SurfaceRowPart: View {
    @ScaledMetric(relativeTo: .body) private var least = 140.0
    let node: Node

    var body: some View {
        let across = SurfaceRow.Across(rawValue: node.string(for: "align") ?? "") ?? .stretch
        SurfaceRow(
            along: .init(rawValue: node.string(for: "justify") ?? "") ?? .start, across: across,
            spacing: SurfaceSpace.part, least: least
        ) {
            ForEach(node.children(for: "children"), id: \.identity) { child in
                SurfaceNode(node: child)
                    .layoutValue(key: SurfaceRow.Weight.self, value: child.double(for: "weight"))
            }
        }
        .environment(\.fillsRow, across == .stretch)
    }
}

private struct SurfaceList: View {
    @Environment(\.threadColumn) private var column
    let node: Node

    var body: some View {
        if node.string(for: "direction") == "horizontal" {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: GalleryCard.gap) {
                    ForEach(node.children(for: "children"), id: \.identity) { child in
                        SurfaceNode(node: child)
                            .frame(width: min(260, max(120, column.width * 0.72)), alignment: .leading)
                    }
                }
                .environment(\.fillsRow, false)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.hidden)
        } else {
            SurfaceColumn(node: node)
        }
    }
}

private struct SurfaceCard: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.fillsRow) private var fillsRow
    let node: Node

    var body: some View {
        if let child = node.child(for: "child") {
            SurfaceNode(node: child)
                .environment(\.threadColumn, column.enclosed(by: 2 * GalleryCard.margin))
                .environment(\.fillsRow, false)
                .padding(GalleryCard.margin)
                .frame(maxWidth: .infinity, maxHeight: fillsRow ? .infinity : nil, alignment: .topLeading)
                .background(Shade.paper, in: GalleryCard.shape)
                .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
        }
    }
}

private struct SurfaceTabs: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.dynamicTypeSize) private var typeSize
    let node: Node
    @State private var selected = 0

    private struct Tab: Identifiable {
        let id: Int
        let title: String
        let content: Node?
    }

    private var tabs: [Tab] {
        (node.array(for: "tabs") ?? []).enumerated().compactMap { index, value in
            guard let tab = value as? ResolvedDictionary else { return nil }
            return Tab(id: index, title: JSONValue(tab["title"]).word ?? "", content: tab["child"] as? Node)
        }
    }

    var body: some View {
        let tabs = tabs
        VStack(alignment: .leading, spacing: SurfaceSpace.part + 2) {
            if tabs.count <= 4, tabs.map(\.title.count).reduce(0, +) <= 32, typeSize <= .xxLarge {
                Picker("", selection: choice) {
                    ForEach(tabs) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } else {
                chips(tabs)
            }
            if let content = tabs.first(where: { $0.id == selected })?.content {
                SurfaceNode(node: content).id(selected)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.fillsRow, false)
    }

    private var choice: Binding<Int> {
        Binding {
            selected
        } set: {
            // One is higher than the other, and the tabs stay where they are.
            conversation.willUnfold()
            selected = $0
        }
    }

    private func chips(_ tabs: [Tab]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(tabs) { tab in
                    SurfaceChip(title: tab.title, isOn: tab.id == selected) { choice.wrappedValue = tab.id }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// One to choose of several in little room.
struct SurfaceChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Shade.link : .words)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isOn ? Shade.linkGround : .hollow, in: .capsule)
                .frame(minHeight: Reach.hand)
                .contentShape(.rect)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SurfaceModal: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(SurfaceModel.self) private var surface
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    let node: Node
    @State private var isOpen = false
    @State private var id = UUID()

    var body: some View {
        if let trigger = node.child(for: "trigger") {
            opener(trigger)
                .environment(\.opensSheet, SheetOpener(id: id) { isOpen = true })
                .sheet(isPresented: $isOpen) {
                    // On the Mac a sheet gets nothing of what's around the thread, so all that
                    // the parts read is here.
                    SurfaceSheet(content: node.child(for: "content")) { isOpen = false }
                        .environment(model)
                        .environment(conversation)
                        .environment(surface)
                        .environment(\.openURL, OpenURLAction(handler: open))
                        .environment(\.opensSheet, nil)
                        .environment(\.fillsRow, false)
                        .dynamicTypeSize(typeSize)
                }
        }
    }

    @ViewBuilder
    private func opener(_ trigger: Node) -> some View {
        if trigger.type == "Button" {
            SurfaceNode(node: trigger)
        } else {
            Button { isOpen = true } label: {
                SurfaceNode(node: trigger).allowsHitTesting(false).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    /// As from the thread. The sheet would only be in the way of another place in the app.
    private func open(_ url: URL) -> OpenURLAction.Result {
        let leadsOut =
            ["http", "https", "mailto"].contains(url.scheme?.lowercased())
            && !ServerAddress.isPage(url, of: conversation.session.profile.serverURL)
        if !leadsOut { isOpen = false }
        openURL(url)
        return .handled
    }
}

private struct SurfaceSheet: View {
    let content: Node?
    let close: () -> Void
    @State private var column = ThreadColumn().enclosed(by: 0)
    /// The thread's would open behind the sheet.
    @State private var show = PictureShow()

    var body: some View {
        NavigationStack {
            ScrollView {
                if let content {
                    SurfaceNode(node: content)
                        .environment(\.threadColumn, column)
                        .frame(maxWidth: ThreadColumn.measure)
                        .padding(ThreadColumn.margin)
                        .frame(maxWidth: .infinity)
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: {
                column = ThreadColumn(in: $0).enclosed(by: 0)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .close, action: close)
                }
            }
        }
        .opensPictures(in: show)
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }
}

// MARK: - What it says

private struct SurfaceWords: View {
    @Environment(SurfaceModel.self) private var surface
    let node: Node

    var body: some View {
        let isCaption = node.string(for: "variant") == "caption"
        MessageTextView(text: surface.words(node.string(for: "text") ?? ""), isQuiet: isCaption)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SurfaceBadge: View {
    let node: Node

    var body: some View {
        let (shade, sign) = look
        HStack(spacing: 4) {
            if let sign { Image(systemName: sign).font(.footnote.bold()).accessibilityHidden(true) }
            Text(node.string(for: "text") ?? "").font(.subheadline.weight(.medium))
        }
        .foregroundStyle(shade)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(shade.opacity(0.14), in: .capsule)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var look: (Shade, String?) {
        switch node.string(for: "tone") {
        case "good": (.going, "checkmark")
        case "warning": (.asking, "exclamationmark")
        case "bad": (.alarming, "xmark")
        case "accent": (.link, nil)
        default: (.softWords, nil)
        }
    }
}

private struct SurfaceTable: View {
    let node: Node
    @State private var most = 20

    /// The same as in bb's web app.
    private static let limit = 500
    private static let step = 100

    var body: some View {
        let columns = node.json("columns").array ?? []
        let rows = (node.json("rows").array ?? []).prefix(Self.limit).compactMap(\.array)
        VStack(alignment: .leading, spacing: 4) {
            MessageTextView(text: MessageText(table(columns, rows.prefix(most)), of: "\(node.place) \(rows.hashValue) \(most)"))
            if rows.count > most {
                Button("Show more") { most += Self.step }
                    .font(.subheadline)
                    .buttonStyle(RoomyButtonStyle(height: Reach.hand))
                    .foregroundStyle(Shade.link)
            }
        }
    }

    private func table(_ columns: [JSONValue], _ rows: ArraySlice<[JSONValue]>) -> MessageText.Table {
        let cells = rows.map { row in
            columns.indices.map { row.indices.contains($0) ? Self.words(row[$0].word ?? "") : AttributedString() }
        }
        return .init(
            alignments: columns.map { column in
                switch column["align"]?.string {
                case "end": .trailing
                case "center": .center
                default: .leading
                }
            },
            rows: [columns.map { AttributedString($0["label"]?.string ?? "") }] + cells, hasHeader: true)
    }

    /// Only what's bold and code is more than its letters.
    static func words(_ source: String) -> AttributedString {
        var text = AttributedString()
        var start = source.startIndex
        for match in source.matches(of: /\*\*([^*]+)\*\*|`([^`]+)`/) {
            text += AttributedString(source[start..<match.range.lowerBound])
            var part = AttributedString(match.1 ?? match.2 ?? "")
            part.inlinePresentationIntent = match.1 == nil ? .code : .stronglyEmphasized
            text += part
            start = match.range.upperBound
        }
        return text + AttributedString(source[start...])
    }
}

private struct SurfaceIcon: View {
    let node: Node

    var body: some View {
        if let name = SurfaceSymbol.name(node.json("name").string ?? "") {
            Image(systemName: name)
                .font(.title3)
                .foregroundStyle(Shade.softWords)
                .frame(minWidth: 26, minHeight: 26)
                .accessibilityHidden(node.explicitAccessibilityAttributes?.label == nil)
        }
    }
}

// MARK: - Buttons

/// Leaves one that can't be tapped as it's drawn. The plain style would fade it, also one
/// that says "Sent".
private struct SurfaceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct SurfaceButton: View {
    @Environment(SurfaceModel.self) private var surface
    @Environment(\.opensSheet) private var opensSheet
    let node: Node

    var body: some View {
        let delivery = surface.deliveries[node.place]
        let canTap = opensSheet != nil || surface.canTap(node)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                // What only leads to more has nothing to tell the agent.
                if let opensSheet { opensSheet.open() } else { surface.tap(node) }
            } label: {
                label(delivery)
            }
            .buttonStyle(SurfaceButtonStyle())
            .disabled(!canTap)
            .sensoryFeedback(.success, trigger: delivery) { _, now in now == .sent }
            .accessibilityValue(delivery == .sent ? "Sent" : "")
            SurfaceMistake(node: node)
        }
    }

    private func label(_ delivery: SurfaceModel.Delivery?) -> some View {
        let variant = node.string(for: "variant")
        let isMain = variant == "primary"
        let isBare = variant == "borderless"
        let isDim = delivery != .sent && opensSheet == nil && !surface.canTap(node)
        return HStack(spacing: 6) {
            switch delivery {
            case .sending: ProgressView().controlSize(.small)
            case .sent: Image(systemName: "checkmark").font(.subheadline.bold()).accessibilityHidden(true)
            case nil: EmptyView()
            }
            content
            // The value of the button says so.
            if delivery == .sent { Text("Sent").font(.subheadline).opacity(0.8).accessibilityHidden(true) }
        }
        .font(.body.weight(.medium))
        .foregroundStyle(isMain && !isDim ? Shade(.white) : isDim ? .softWords : .link)
        .padding(.horizontal, isBare ? 0 : 18)
        .padding(.vertical, 9)
        .frame(minHeight: Reach.hand)
        .background(isBare ? Shade(.clear) : isMain && !isDim ? .suggestion : .hollow, in: .capsule)
        .contentShape(.capsule)
        .lightsUp(in: .capsule)
    }

    @ViewBuilder
    private var content: some View {
        if let child = node.child(for: "child") {
            if child.type == "Text" {
                Text(surface.label(of: child)).multilineTextAlignment(.leading)
            } else {
                SurfaceNode(node: child).allowsHitTesting(false)
            }
        }
    }
}

enum SurfaceSymbol {
    /// The system's sign for one of A2UI's.
    static func name(_ name: String) -> String? {
        let parts = name.split(separator: "_")
        let camel = parts.prefix(1).map(String.init) + parts.dropFirst().map(\.capitalized)
        return known[camel.joined()]
    }

    private static let known = [
        "accountCircle": "person.crop.circle", "add": "plus", "arrowBack": "arrow.backward",
        "arrowForward": "arrow.forward", "arrowUpward": "arrow.up", "arrowUp": "arrow.up",
        "arrowDownward": "arrow.down", "arrowDown": "arrow.down", "attachFile": "paperclip",
        "calendarToday": "calendar", "call": "phone", "camera": "camera", "check": "checkmark",
        "close": "xmark", "delete": "trash", "directionsRun": "figure.run",
        "download": "arrow.down.to.line", "edit": "pencil", "error": "exclamationmark.circle",
        "event": "calendar.badge.clock", "fastForward": "forward.fill", "favorite": "heart.fill",
        "favoriteOff": "heart", "folder": "folder", "help": "questionmark.circle", "home": "house",
        "info": "info.circle", "locationOn": "mappin.and.ellipse", "lock": "lock",
        "lockOpen": "lock.open", "mail": "envelope", "menu": "line.3.horizontal",
        "moreHoriz": "ellipsis", "moreVert": "ellipsis", "notifications": "bell",
        "notificationsOff": "bell.slash", "pause": "pause.fill", "payment": "creditcard",
        "person": "person", "phone": "phone", "photo": "photo", "play": "play.fill",
        "print": "printer", "priorityHigh": "exclamationmark.triangle", "refresh": "arrow.clockwise",
        "rewind": "backward.fill", "search": "magnifyingglass", "send": "paperplane",
        "settings": "gearshape", "share": "square.and.arrow.up", "shoppingCart": "cart",
        "skipNext": "forward.end.fill", "skipPrevious": "backward.end.fill", "star": "star.fill",
        "starHalf": "star.leadinghalf.filled", "starOff": "star", "stop": "stop.fill",
        "trendingDown": "chart.line.downtrend.xyaxis", "trendingUp": "chart.line.uptrend.xyaxis",
        "upload": "arrow.up.to.line", "visibility": "eye", "visibilityOff": "eye.slash",
        "volumeDown": "speaker.wave.1", "volumeMute": "speaker.slash", "volumeOff": "speaker.slash",
        "volumeUp": "speaker.wave.3", "warning": "exclamationmark.triangle",
    ]
}
