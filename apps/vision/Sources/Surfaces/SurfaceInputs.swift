import A2UICore
import SwiftUI

/// What's wrong with a part, once the person did something.
struct SurfaceMistake: View {
    @Environment(SurfaceModel.self) private var surface
    let node: Node

    var body: some View {
        if surface.isTouched, let error = node.validationErrors.first(where: { !$0.isEmpty }) {
            Text(error)
                .font(.subheadline)
                .foregroundStyle(Shade.alarming)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Node {
    /// The place in the surface's data that an input writes to. Without one it stays as it is.
    @MainActor
    fileprivate func write(_ value: JSONValue) {
        switch properties["value"] {
        case let bound as DataBinding<String>: bound.set(value.word ?? "")
        case let bound as DataBinding<Bool>: if case .bool(let isOn) = value { bound.set(isOn) }
        case let bound as DataBinding<Double>: if case .number(let number) = value { bound.set(number) }
        case let bound as DataBinding<[String]>: bound.set((value.array ?? []).compactMap(\.string))
        case let bound as DataBinding<CoreValue>: if let core = value.core { bound.set(core) }
        default: break
        }
    }
}

/// An input with its name above it and what's wrong with it below.
private struct SurfaceInput<Content: View>: View {
    let node: Node
    var name: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let name, !name.isEmpty {
                Text(name).font(.subheadline).foregroundStyle(Shade.softWords).accessibilityHidden(true)
            }
            content
            SurfaceMistake(node: node)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SurfaceTextField: View {
    let node: Node

    var body: some View {
        let name = node.string(for: "label") ?? ""
        SurfaceInput(node: node, name: name) {
            field
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: Reach.hand)
                .background(Shade.hollow, in: .rect(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(name)
        }
    }

    private var text: Binding<String> {
        Binding { node.string(for: "value") ?? "" } set: { node.write(.string($0)) }
    }

    @ViewBuilder
    private var field: some View {
        let prompt = node.string(for: "placeholder") ?? ""
        switch node.string(for: "variant") {
        case "obscured": SecureField(prompt, text: text)
        case "longText": TextField(prompt, text: text, axis: .vertical).lineLimit(3...10)
        case "number": TextField(prompt, text: text).keyboardType(.numbersAndPunctuation)
        default: TextField(prompt, text: text)
        }
    }
}

struct SurfaceCheckBox: View {
    let node: Node

    var body: some View {
        SurfaceInput(node: node) {
            Toggle(isOn: Binding { node.bool(for: "value") ?? false } set: { node.write(.bool($0)) }) {
                Text(node.string(for: "label") ?? "").fixedSize(horizontal: false, vertical: true)
            }
            .tint(Shade.suggestion)
            .frame(minHeight: Reach.hand)
        }
    }
}

struct SurfaceChoices: View {
    let node: Node
    @State private var search = ""

    private struct Option: Identifiable, Equatable {
        let label, value: String
        var id: String { value }
    }

    private var options: [Option] {
        (node.json("options").array ?? []).compactMap { option in
            if let word = option.word { return Option(label: word, value: word) }
            guard let value = option["value"]?.word else { return nil }
            return Option(label: option["label"]?.word ?? value, value: value)
        }
    }

    private var chosen: [String] {
        let value = node.json("value")
        return value.array?.compactMap(\.word) ?? value.word.map { $0.isEmpty ? [] : [$0] } ?? []
    }

    private var isSingle: Bool { node.string(for: "variant") != "multipleSelection" }

    var body: some View {
        let options = options.filter { search.isEmpty || $0.label.localizedStandardContains(search) }
        let name = node.string(for: "label")
        SurfaceInput(node: node, name: name) {
            if node.bool(for: "filterable") == true {
                TextField("Search", text: $search)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(minHeight: Reach.hand)
                    .background(Shade.hollow, in: .rect(cornerRadius: 12, style: .continuous))
            }
            Group {
                if node.string(for: "displayStyle") == "chips" {
                    FlowLayout(spacing: 6) {
                        ForEach(options) { option in
                            SurfaceChip(title: option.label, isOn: chosen.contains(option.value)) { pick(option) }
                        }
                    }
                } else {
                    rows(options)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name ?? "")
        }
    }

    private func pick(_ option: Option) {
        var chosen = chosen
        if isSingle {
            chosen = [option.value]
        } else if let index = chosen.firstIndex(of: option.value) {
            chosen.remove(at: index)
        } else {
            chosen.append(option.value)
        }
        node.write(.array(chosen.map(JSONValue.string)))
    }

    private func rows(_ options: [Option]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(options) { option in
                let isOn = chosen.contains(option.value)
                Button { pick(option) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: sign(isOn))
                            .font(.title3)
                            .foregroundStyle(isOn ? Shade.link : .softWords)
                            .contentTransition(.symbolEffect(.replace))
                        Text(option.label).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: Reach.hand)
                    .contentShape(.rect)
                    .lightsUp(in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func sign(_ isOn: Bool) -> String {
        if isSingle { return isOn ? "largecircle.fill.circle" : "circle" }
        return isOn ? "checkmark.square.fill" : "square"
    }
}

struct SurfaceSlider: View {
    let node: Node

    var body: some View {
        let low = node.double(for: "min") ?? 0
        let high = max(node.double(for: "max") ?? 100, low + .ulpOfOne)
        let value = min(max(node.double(for: "value") ?? low, low), high)
        let name = node.string(for: "label") ?? ""
        SurfaceInput(node: node) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                Spacer(minLength: 8)
                Text(SurfaceNumber.text(value)).monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .accessibilityHidden(true)
            slider(
                Binding { value } set: { node.write(.number($0)) }, in: low...high,
                steps: node.double(for: "steps")
            )
            .tint(Shade.suggestion)
            .frame(minHeight: Reach.hand)
            .accessibilityLabel(name)
            .accessibilityValue(SurfaceNumber.text(value))
        }
    }

    @ViewBuilder
    private func slider(_ value: Binding<Double>, in range: ClosedRange<Double>, steps: Double?) -> some View {
        if let steps, steps >= 1 {
            Slider(value: value, in: range, step: (range.upperBound - range.lowerBound) / steps)
        } else {
            Slider(value: value, in: range)
        }
    }
}

struct SurfaceDatePicker: View {
    let node: Node

    private var kind: SurfaceDate.Kind {
        switch (node.bool(for: "enableDate") ?? false, node.bool(for: "enableTime") ?? false) {
        case (true, true): .both
        case (false, true): .time
        default: .date
        }
    }

    var body: some View {
        let kind = kind
        let written = node.string(for: "value") ?? ""
        let date = SurfaceDate.read(written)
        let name = node.string(for: "label") ?? ""
        SurfaceInput(node: node) {
            HStack {
                Text(name)
                Spacer(minLength: 8)
                if let date {
                    DatePicker(
                        name,
                        selection: Binding { date } set: { node.write(.string(SurfaceDate.write($0, kind))) },
                        in: range(date), displayedComponents: kind.components
                    )
                    .labelsHidden()
                } else {
                    // A date nobody chose shouldn't look like an answer.
                    Button("Choose") { node.write(.string(SurfaceDate.write(first, kind))) }
                        .buttonStyle(RoomyButtonStyle(height: Reach.hand))
                        .foregroundStyle(Shade.link)
                }
            }
            .frame(minHeight: Reach.hand)
        }
    }

    private var low: Date? { node.string(for: "min").flatMap(SurfaceDate.read) }
    private var high: Date? { node.string(for: "max").flatMap(SurfaceDate.read) }

    private var first: Date { max(low ?? .distantPast, min(high ?? .distantFuture, .now)) }

    private func range(_ date: Date) -> ClosedRange<Date> {
        min(low ?? .distantPast, date)...max(high ?? .distantFuture, date)
    }
}

/// Dates and times as A2UI writes them: "2026-03-04", "09:30", or both with a T between.
enum SurfaceDate {
    enum Kind {
        case date, time, both

        var components: DatePickerComponents {
            switch self {
            case .date: .date
            case .time: .hourAndMinute
            case .both: [.date, .hourAndMinute]
            }
        }
    }

    static func read(_ text: String) -> Date? {
        if text.contains("T"), let date = try? Date(text, strategy: .iso8601) { return date }
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd", "HH:mm:ss", "HH:mm"] {
            if let date = formatter(format).date(from: text) { return date }
        }
        return nil
    }

    /// In the person's own time, as the web's own fields have it.
    static func write(_ date: Date, _ kind: Kind) -> String {
        switch kind {
        case .date: formatter("yyyy-MM-dd").string(from: date)
        case .time: formatter("HH:mm").string(from: date)
        case .both: formatter("yyyy-MM-dd'T'HH:mm").string(from: date)
        }
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.isLenient = false
        formatter.dateFormat = format
        return formatter
    }
}
