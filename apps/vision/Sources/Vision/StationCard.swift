import SwiftUI

/// The figures behind a tower, and the way to its threads.
struct StationCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let station: Station
    let onClose: () -> Void

    var body: some View {
        let asked = station.asked(on: model.board)
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Text(station.title).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 12)
                if let thread = station.thread {
                    Button("Open") { open(thread.id, in: thread.projectID) }
                }
                Button("Close", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            if let headline = station.coordinator?.headline {
                Text(headline).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            if !asked.isEmpty { questions(asked) }
            figures(isAsking: !asked.isEmpty)
            // Those that go on or wait for the person.
            let threads = station.workers.filter { worker in
                worker.state != .idle && worker.state != .unread
                    && !asked.contains { $0.threadID == worker.id }
            }
            if !threads.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(threads.prefix(4)) { thread in
                        Button { open(thread.id, in: thread.projectID) } label: {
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
        // The inbox leaves out those the person snoozed.
        .task(id: reference) {
            if let reference { await model.board.watchCard(of: reference) }
        }
    }

    private var reference: ThreadReference? {
        guard let thread = station.thread, let profile = model.activeProfileID else { return nil }
        return ThreadReference(profileID: profile, threadID: thread.id, projectID: thread.projectID)
    }

    /// The question mark on the tower, in words, each with the way to answer it.
    private func questions(_ asked: [Station.Question]) -> some View {
        let shown = 3
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(asked.prefix(shown)) { question in
                Button {
                    open(question.threadID, in: question.projectID, showsCard: question.isOnCard)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
                        Text(question.text)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 18))
                .accessibilityLabel(question.text)
                .accessibilityHint("Opens it to answer")
                .accessibilityIdentifier("station-question")
            }
            if asked.count > shown {
                Text("and \(asked.count - shown) more")
                    .font(.callout).foregroundStyle(.secondary).padding(.leading, 16)
            }
        }
    }

    private func figures(isAsking: Bool) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
            if station.questions > 0, !isAsking {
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
    private func open(_ threadID: String, in projectID: String, showsCard: Bool = false) {
        guard let profile = model.activeProfileID else { return }
        let thread = ThreadReference(
            profileID: profile, threadID: threadID, projectID: projectID)
        model.requestedPage = .init(path: thread.path, showsCard: showsCard)
        openWindow(id: WindowID.main)
    }
}
