import SwiftUI

/// The figures behind a tower, and the way to its threads.
struct StationCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let station: Station
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Text(station.title).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 12)
                if let thread = station.thread { Button("Open") { open(thread) } }
                Button("Close", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            if let headline = station.coordinator?.headline {
                Text(headline).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            figures
            // Those that go on or wait for the person.
            let threads = station.workers.filter { $0.state != .idle && $0.state != .unread }
            if !threads.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(threads.prefix(4)) { thread in
                        Button { open(thread) } label: {
                            HStack(spacing: 10) {
                                Text(thread.title).lineLimit(1)
                                Spacer(minLength: 0)
                                if thread.state == .needsYou || thread.state == .failed {
                                    StateBadge(state: thread.state)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .buttonBorderShape(.roundedRectangle)
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 480)
        .glassBackgroundEffect()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("station-card")
    }

    private var figures: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
            if station.questions > 0 {
                row("Questions", Text(station.questions, format: .number).foregroundStyle(.orange))
            }
            if !station.pulls.isEmpty { row("Pull requests", pulls) }
            if let metrics = station.coordinator?.metrics {
                row("Open issues", Text(issues(metrics)))
                row("Closed", Text("\(station.pace) a day"))
            } else if station.throughput > 0 {
                row("Threads settled", Text("\(station.pace) a day"))
            }
            if let hours = station.coordinator?.resolutionHours, hours.contains(where: { $0 != nil }) {
                row("Time to resolve", ResolutionSparkline(hours: hours))
            }
        }
    }

    private func row(_ label: String, _ value: some View) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            value.frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var pulls: Text {
        let drafts = station.pulls.count(where: \.isDraft)
        let failing = station.pulls.count(where: \.isFailing)
        let open = station.pulls.count - drafts
        let known = [open > 0 ? "\(open) open" : nil, drafts > 0 ? "\(drafts) in draft" : nil]
            .compactMap { $0 }.joined(separator: ", ")
        guard failing > 0 else { return Text(known) }
        return Text("\(known), \(Text("\(failing) failing").foregroundStyle(.red))")
    }

    private func issues(_ metrics: Coordinator.Metrics) -> String {
        guard metrics.issues > 0, let days = metrics.drainDays else { return "\(metrics.issues)" }
        return days < 1
            ? "\(metrics.issues), done within a day at this rate"
            : "\(metrics.issues), done in \(days) day\(days == 1 ? "" : "s") at this rate"
    }

    /// In the main window, whose toolbar gives the thread one of its own.
    private func open(_ thread: ThreadSummary) {
        guard let profile = model.activeProfileID else { return }
        model.requestedPath =
            ThreadReference(profileID: profile, threadID: thread.id, projectID: thread.projectID)
            .path
        openWindow(id: WindowID.main)
    }
}
