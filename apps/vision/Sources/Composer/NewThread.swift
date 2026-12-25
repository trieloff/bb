import SwiftUI

/// What a thread yet to start is given, where its messages will be: one of the
/// projects used last, and what else the page has in the line under its box.
struct NewThreadLayer: View {
    let shell: WebShell

    private var composer: PageComposer { shell.composer }

    var body: some View {
        if let footer = composer.beginning, let state = composer.state {
            let scale = shell.webView.scrollView.zoomScale
            let width = state.frame.width * scale
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(footer.leading.filter { $0.kind == .project }) {
                            ProjectTiles(shell: shell, control: $0, isWide: width >= 560)
                        }
                        let others = (footer.leading + footer.trailing).filter { $0.kind != .project }
                        if !others.isEmpty {
                            DetailsGroup(ground: .hollow) {
                                ForEach(others) { SettingRow(composer: composer, control: $0) }
                            }
                        }
                    }
                    .frame(width: width)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                // The page may have something beside this.
                .frame(
                    width: 2 * (state.frame.x + state.frame.width / 2) * scale,
                    height: height(proxy, state.frame, scale))
            }
            // The page's own height tells of a keyboard.
            .ignoresSafeArea(.keyboard)
            .opacity(isInTheWay(state) ? 0 : 1)
            .allowsHitTesting(!isInTheWay(state))
            .accessibilityHidden(isInTheWay(state))
        }
    }

    /// What the page suggests, or shows itself, needs the room.
    private func isInTheWay(_ state: PageComposer.State) -> Bool {
        state.isCovered || composer.suggestions != nil
    }

    /// As far down as the box, which is where the host puts it.
    private func height(
        _ proxy: GeometryProxy, _ box: PageComposer.State.Frame, _ scale: Double
    ) -> Double {
        let room = composer.room - ConversationLayer.inset(proxy)
        let end =
            composer.isBroughtDown
            ? min(proxy.size.height, room) - PageComposer.margin
            : room - (box.viewport - box.y - box.height) * scale
        return max(0, end - composer.height - 8)
    }
}

/// The projects used last, each a tap away, and the way to all of them.
private struct ProjectTiles: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let shell: WebShell
    let control: PageComposer.Control
    let isWide: Bool
    /// The one just tapped, until the page has it too.
    @State private var asked: Tile?

    private struct Tile: Equatable, Identifiable {
        /// As the page's own list has it.
        let id: String
        let name: String
        let symbol: String

        static let without = Tile(
            id: "no-project", name: "No project", symbol: "folder.badge.minus")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Project")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Shade.softWords)
                .padding(.horizontal, 14)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns),
                spacing: 10
            ) {
                ForEach(tiles) { tile in
                    AnchoredView { frame in
                        Button {
                            choose(tile, at: frame())
                        } label: {
                            label(tile.name, tile.symbol, isChosen: tile.name == chosen)
                        }
                        .accessibilityAddTraits(tile.name == chosen ? .isSelected : [])
                        .accessibilityIdentifier("project")
                    }
                }
                AnchoredView { frame in
                    Button {
                        shell.composer.press(control, at: frame())
                    } label: {
                        label("All projects", "ellipsis", isChosen: false)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(control.isDisabled)
        }
        .onChange(of: control) { asked = nil }
        .task(id: asked) {
            // The page may have shown its list instead.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { asked = nil }
        }
    }

    private var columns: Int { typeSize.isAccessibilitySize ? 1 : isWide ? 3 : 2 }

    private var chosen: String? { (asked ?? current)?.name }

    private var current: Tile? {
        if control.icon == "FolderMinus" { return .without }
        return control.label.map { Tile(id: $0, name: $0, symbol: "folder") }
    }

    /// The one chosen is among them, however long ago it was used.
    private var tiles: [Tile] {
        let count = isWide ? 7 : 4
        // The app only knows those of one server.
        let board = shell.profile.id == shell.model.activeProfileID ? shell.model.board : nil
        var recent = (board?.projects.recent ?? []).prefix(count)
            .map { Tile(id: $0.id, name: $0.name, symbol: "folder") }
        if !control.isDisabled, let current, current != .without,
            !recent.contains(where: { $0.name == current.name })
        {
            recent = [current] + recent.prefix(count - 1)
        }
        return recent + [.without]
    }

    private func choose(_ tile: Tile, at frame: CGRect) {
        guard tile.name != chosen else { return }
        asked = tile
        shell.composer.choose(tile.id, of: control, at: frame)
    }

    private func label(_ name: String, _ symbol: String, isChosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(isChosen ? Shade.link : Shade.softWords)
                .frame(width: 24)
            Text(name).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            if isChosen {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Shade.link)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: BoxSize.target + 4)
        .background(isChosen ? Shade.linkGround : Shade.hollow, in: shape)
        .contentShape(shape)
        .lightsUp(in: shape)
    }
}

/// What one of the page's buttons is about, and what is chosen there.
private struct SettingRow: View {
    let composer: PageComposer
    let control: PageComposer.Control

    var body: some View {
        if control.kind == .label {
            words(control.title, value: nil)
        } else {
            AnchoredView { frame in
                Button {
                    composer.press(control, at: end(of: frame()))
                } label: {
                    words(name, value: value)
                }
                .buttonStyle(.plain)
                .disabled(control.isDisabled)
                .accessibilityLabel(name)
                .accessibilityValue(value ?? "")
            }
        }
    }

    private var name: String { value == nil ? control.label ?? control.title : control.title }

    /// Some of the page's buttons only say what is chosen.
    private var value: String? { control.label == control.title ? nil : control.label }

    /// What opens points at the choice.
    private func end(of frame: CGRect) -> CGRect {
        let width = min(140, frame.width)
        return CGRect(x: frame.maxX - width, y: frame.minY, width: width, height: frame.height)
    }

    private func words(_ name: String, value: String?) -> some View {
        HStack(spacing: 12) {
            ControlIcon(control: control, side: 17).foregroundStyle(Shade.softWords).frame(width: 22)
            Text(name).fontWeight(.medium).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 6)
            if let value {
                Text(value).foregroundStyle(Shade.softWords).lineLimit(1)
            }
            if control.kind != .label {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: BoxSize.target + 4)
        .contentShape(.rect)
        .lightsUp(in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
