import RealityKit
import SwiftUI

/// The coordinators' projects as towers on a tray, to see from across the room
/// where work piles up, where it flows and where the person is needed.
struct OverviewVolume: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var scene = OverviewScene()
    /// The station whose figures show under the tray.
    @State private var selected: String?

    /// In meters.
    static let size = Size3D(width: 0.88, height: 0.5, depth: 0.46)

    var body: some View {
        let stations = Array(Station.stations(of: model.board).prefix(OverviewScene.capacity))
        RealityView { content in
            content.add(scene.root)
            scene.onActivate = { id in
                withAnimation { selected = selected == id ? nil : id }
            }
            scene.activation = content.subscribe(to: AccessibilityEvents.Activate.self) { event in
                scene.activate(event.entity)
            }
        } update: { _ in
            scene.sync(stations, selected: selected, animates: !reduceMotion)
        }
        .gesture(TapGesture().targetedToAnyEntity().onEnded { scene.activate($0.entity) })
        .overlay {
            if stations.isEmpty { empty }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront), contentAlignment: .top) {
            if let station = stations.first(where: { $0.id == selected }) {
                StationCard(station: station) { withAnimation { selected = nil } }
            } else if !stations.isEmpty {
                OverviewSummary(stations: stations)
            }
        }
        .task { await model.board.watch() }
        // Closing the window from its own bar only sends it to the background.
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.isOverviewOpen = phase != .background
        }
        .onDisappear { model.isOverviewOpen = false }
    }

    private var empty: some View {
        ContentUnavailableView(
            "All quiet", systemImage: "square.stack.3d.up",
            description: Text(
                model.activeProfile == nil
                    ? "Add a bb server to see its projects here."
                    : "Projects appear here while there is work in them.")
        )
        .frame(width: 420, height: 260)
        .glassBackgroundEffect()
    }
}

/// The sums of what stands on the tray, and what each part of a tower means.
private struct OverviewSummary: View {
    let stations: [Station]
    @State private var showsLegend = false

    var body: some View {
        HStack(spacing: 20) {
            figure(questions, "to answer", "questionmark.circle.fill", .orange)
            figure(pulls, "pull requests", "arrow.triangle.pull", .green)
            figure(failing, "failing", "xmark", .red)
            figure(Int(throughput.rounded()), "done a day", "checkmark.circle.fill", .purple)
            Button("What the towers show", systemImage: "info.circle") { showsLegend = true }
                .labelStyle(.iconOnly)
                .popover(isPresented: $showsLegend) { TowerLegend() }
        }
        .padding(.leading, 24)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .glassBackgroundEffect()
    }

    @ViewBuilder
    private func figure(_ value: Int, _ label: String, _ symbol: String, _ color: Color) -> some View {
        if value > 0 {
            Label {
                Text("\(value) \(label)")
            } icon: {
                Image(systemName: symbol).foregroundStyle(color)
            }
        }
    }

    private var questions: Int { stations.reduce(0) { $0 + $1.questions } }
    private var pulls: Int { stations.reduce(0) { $0 + $1.pulls.count } }
    private var failing: Int { stations.reduce(0) { $0 + $1.pulls.count(where: \.isFailing) } }
    private var throughput: Double { stations.reduce(0) { $0 + $1.throughput } }
}

private struct TowerLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            row("questionmark", .orange, "Question", "One waits for your answer.")
            row("circle.fill", .green, "Disc", "An open pull request.")
            row("circle.circle", .secondary, "Ring", "A draft pull request.")
            row("square.fill", .red, "Square", "A pull request with failing checks.")
            row(
                "circle.dotted", .purple, "Beads around it",
                "One for each issue closed on an average day.")
            row(
                "circle.bottomhalf.filled", .secondary, "Base",
                "The wider, the more open issues. Its rim lights up while the coordinator works.")
            row(
                "person.3.fill", .blue, "Pegs on the base",
                "The project's open threads. Blue ones are running.")
        }
        .padding(28)
        .frame(width: 440)
    }

    private func row(
        _ symbol: String, _ color: Color, _ title: String, _ text: String
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Keeps one tower per station, moving it when the order changes rather than
/// building the scene again.
@MainActor
final class OverviewScene {
    static let capacity = 10

    let root = Entity()
    var onActivate: ((String) -> Void)?
    var activation: EventSubscription?
    private var towers: [String: Tower] = [:]
    private var steps: [Entity] = []
    private var stepCounts: [Int] = []

    init() {
        TurnComponent.registerComponent()
        TurnSystem.registerSystem()
    }

    func sync(_ stations: [Station], selected: String?, animates: Bool) {
        let ids = Set(stations.map(\.id))
        for (id, tower) in towers where !ids.contains(id) {
            tower.root.removeFromParent()
            towers[id] = nil
        }
        for (index, station) in stations.enumerated() {
            let position = Self.position(index, of: stations.count)
            if var tower = towers[station.id] {
                tower.show(station, animates: animates)
                towers[station.id] = tower
                if distance(tower.root.position, position) > 0.0005 {
                    tower.root.move(
                        to: Transform(translation: position), relativeTo: root,
                        duration: animates ? 0.6 : 0, timingFunction: .easeInOut)
                }
            } else {
                let tower = Tower(station, animates: animates)
                tower.root.position = position
                root.addChild(tower.root)
                towers[station.id] = tower
            }
        }
        for (id, tower) in towers { tower.lift(id == selected, animates: animates) }
        buildTray(for: stations.count)
    }

    func activate(_ entity: Entity) {
        if towers[entity.name] != nil { onActivate?(entity.name) }
    }

    // MARK: - Places

    private static let spacing: Float = 0.152
    /// The floor of the front row and of the back one, which looks over it.
    private static let floors: [Float] = [-0.2, -0.1]
    private static let depths: [Float] = [0.1, -0.08]

    private static func rows(_ count: Int) -> [Int] {
        count <= 5 ? [count] : [count - count / 2, count / 2]
    }

    /// Two rows, the back one between the towers in front of it.
    static func position(_ index: Int, of count: Int) -> SIMD3<Float> {
        let rows = rows(count)
        let row = index < rows[0] ? 0 : 1
        let place = Float(row == 0 ? index : index - rows[0])
        let isEven = rows.count == 2 && rows[0] == rows[1]
        let shift: Float = isEven ? (row == 0 ? -0.25 : 0.25) : 0
        let x = (place - Float(rows[row] - 1) / 2 + shift) * spacing
        return [x, floors[row], rows.count == 1 ? 0 : depths[row]]
    }

    private func buildTray(for count: Int) {
        let rows = count == 0 ? [] : Self.rows(count)
        guard rows != stepCounts else { return }
        stepCounts = rows
        for step in steps { step.removeFromParent() }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: 0.14, alpha: 1))
        material.roughness = 0.5
        material.blending = .transparent(opacity: 0.55)
        let width = Float(rows.first ?? 0) * Self.spacing + (rows.count == 2 ? 0.08 : 0.03)
        steps = rows.indices.map { row in
            let floor = Self.floors[row]
            // The back step reaches down to the front one's floor.
            let height: Float = row == 0 ? 0.012 : floor - Self.floors[0] + 0.012
            let step = ModelEntity(
                mesh: .generateBox(
                    width: min(width, 0.87), height: height, depth: 2 * Tower.reach,
                    cornerRadius: 0.006),
                materials: [material])
            step.position = [0, floor - height / 2, rows.count == 1 ? 0 : Self.depths[row]]
            root.addChild(step)
            return step
        }
    }
}
