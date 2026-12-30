import SwiftUI

extension SearchToken {
    init(_ topic: Topic) {
        self = .topic(id: topic.id, name: topic.name, threadIDs: Set(topic.threadIds))
    }
}

extension Pace {
    /// A topic's days, drawn as a coordinator's are: from nothing at the bottom up to its
    /// busiest day.
    init(_ topic: Topic) {
        let most = Double(max(1, topic.days.max() ?? 1))
        self.init(id: topic.id, hours: topic.days.map { pow(10, Double($0) / most * 3 - 1) })
    }
}

extension Topic {
    /// The last seven days next to the seven before.
    var trend: String {
        let half = days.count / 2
        let (before, now) = (days.prefix(half).reduce(0, +), days.suffix(half).reduce(0, +))
        return now > before
            ? "more than last week" : now < before ? "less than last week" : "as much as last week"
    }

    /// How many threads, and in which project if it's in one.
    func size(_ names: [String: String]) -> String {
        [Self.count(threadIds.count, "thread"), project(names)].compactMap(\.self).joined(separator: ", ")
    }

    func spokenSize(_ names: [String: String]) -> String {
        [Self.count(threadIds.count, "thread"), project(names) ?? Self.count(projectIds.count, "project")]
            .joined(separator: ", ")
    }

    private func project(_ names: [String: String]) -> String? {
        projectIds.count == 1 ? projectIds.first.flatMap { names[$0] } : nil
    }

    static func count(_ count: Int, _ thing: String) -> String {
        "\(count.formatted()) \(thing)\(count == 1 ? "" : "s")"
    }
}

/// A topic with how much of it there is, and with its two weeks as a line or a sign.
struct TopicRow: View {
    enum Side { case line, sign }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let topic: Topic
    let side: Side
    @ScaledMetric(relativeTo: .subheadline) private var width = 84.0
    @ScaledMetric(relativeTo: .subheadline) private var height = 28.0

    var body: some View {
        let names = Dictionary(model.board.projects.map { ($0.id, $0.name) }) { first, _ in first }
        content(topic.size(names))
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(topic.name), \(topic.spokenSize(names)), \(topic.trend)")
    }

    @ViewBuilder
    private func content(_ size: String) -> some View {
        switch side {
        case .line:
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                words(size)
                PaceLine(pace: Pace(topic), shade: Shade(.accentColor), width: 1.7)
                    .frame(width: width, height: height)
            }
        case .sign:
            Label {
                words(size)
            } icon: {
                Image(systemName: SearchToken(topic).symbol).foregroundStyle(.tint)
            }
        }
    }

    private func words(_ size: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(topic.name).lineLimit(2)
            Text(size).font(.subheadline).foregroundStyle(Shade.softWords.inRow).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What may be meant by the letters typed: the topic that fits, and words to search for.
struct SuggestionSections: View {
    @Environment(AppPlaces.self) private var places
    let suggestions: [Suggestion]
    let onChoose: (Suggestion) -> Void

    var body: some View {
        if places.isStacked {
            // Above an iPhone's keyboard there's to be room for what was found, too.
            if !suggestions.isEmpty { section(nil, Array(suggestions.prefix(3))) }
        } else {
            let topics = suggestions.filter { $0.topic != nil }
            let others = suggestions.filter { $0.topic == nil }
            if !topics.isEmpty { section("Topic", topics) }
            if !others.isEmpty { section("Suggestions", others) }
        }
    }

    private func section(_ title: String?, _ suggestions: [Suggestion]) -> some View {
        Section {
            ForEach(suggestions) { suggestion in
                Button {
                    onChoose(suggestion)
                } label: {
                    row(suggestion).frame(maxWidth: .infinity, alignment: .leading)
                }
                #if targetEnvironment(macCatalyst)
                    .buttonStyle(.plain)
                #endif
                .foregroundStyle(.primary)
            }
            .selectionDisabled()
        } header: {
            if let title { SearchHeading(title: title, count: nil) }
        }
    }

    @ViewBuilder
    private func row(_ suggestion: Suggestion) -> some View {
        if let topic = suggestion.topic, !places.isStacked {
            TopicRow(topic: topic, side: .sign)
        } else {
            Label {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(suggestion.text).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(Topic.count(suggestion.threads, "thread"))
                        .font(.subheadline).monospacedDigit().foregroundStyle(Shade.softWords.inRow).fixedSize()
                }
            } icon: {
                Image(systemName: suggestion.topic.map { SearchToken($0).symbol } ?? "magnifyingglass")
                    .foregroundStyle(.tint)
            }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityHint(suggestion.topic == nil ? "" : "Lists the topic's threads")
        }
    }
}
