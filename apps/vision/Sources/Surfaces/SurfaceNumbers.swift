import Foundation

/// What a chart draws, apart from the drawing.
struct SurfaceChartData: Equatable {
    static let mostSeries = 6
    static let mostPoints = 400

    let xs: [String]
    /// A single one without a name is "".
    let series: [String]
    private let values: [String: [String: Double]]

    /// `x`, `y` and `series` are the keys in the rows. What isn't a row is passed over.
    init(_ data: JSONValue, x: String, y: String, series: String?) {
        var (xs, names): ([String], [String]) = ([], [])
        var values: [String: [String: Double]] = [:]
        for row in (data.array ?? []).prefix(Self.mostPoints * Self.mostSeries) {
            guard let at = row[x]?.word else { continue }
            let name = series.flatMap { row[$0]?.word } ?? ""
            if !xs.contains(at) {
                guard xs.count < Self.mostPoints else { continue }
                xs.append(at)
            }
            if !names.contains(name) {
                guard names.count < Self.mostSeries else { continue }
                names.append(name)
            }
            values[name, default: [:]][at] = row[y]?.amount
        }
        (self.xs, self.series, self.values) = (xs, names, values)
    }

    /// Nil where there's a gap.
    func value(_ x: String, _ series: String) -> Double? { values[series]?[x] }

    private var all: [Double] { values.values.flatMap(\.values) }
    var low: Double { min(0, all.min() ?? 0) }
    var high: Double { max(0, all.max() ?? 0) }
}

extension JSONValue {
    /// A text or a number, as it's read.
    var word: String? {
        switch self {
        case .string(let text): text
        case .number(let number): Int64(exactly: number).map(String.init) ?? "\(number)"
        default: nil
        }
    }

    /// Agents also write a number as a text.
    fileprivate var amount: Double? {
        switch self {
        case .number(let number): number
        case .string(let text): Double(text.trimmingCharacters(in: .whitespaces))
        default: nil
        }
    }
}

enum SurfaceNumber {
    /// The same as in bb's web app.
    static func text(_ value: Double, unit: String = "") -> String {
        let isLong = abs(value) >= 10_000
        let style = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "en_US"))
            .rounded(rule: .toNearestOrAwayFromZero)
        let text = value.formatted(
            isLong
                ? style.notation(.compactName).precision(.fractionLength(0...1))
                : style.precision(.fractionLength(0...2)))
        return switch unit {
        case "$", "€", "£": unit + text
        case "%": text + unit
        case "": text
        default: "\(text) \(unit)"
        }
    }
}
