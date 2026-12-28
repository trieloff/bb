import CarPlay
import SwiftUI

/// The pictures on the car's screen, for light and dark.
@MainActor
enum CarSign {
    /// A colour to choose, written as #RRGGBB.
    static func dot(_ code: String) -> UIImage? {
        guard let hex = UInt32(code.dropFirst(), radix: 16) else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
            UIColor(Color(hex: hex)).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        }
    }

    /// CarPlay fills the whole button with it, so it needs room around it.
    static func button(_ name: String) -> UIImage { symbol(name, size: 16, side: 40, in: .words) }

    static func voice(_ state: CarPlan.Voice) -> UIImage {
        switch state {
        case .connecting: symbol("ellipsis", size: 60, in: .softWords)
        case .listening: symbol("waveform", size: 60, in: .words)
        case .speaking: symbol("waveform", size: 60, in: .news)
        case .muted: symbol("microphone.slash.fill", size: 60, in: .softWords)
        }
    }

    /// In a square, so that rows line up. CarPlay draws it elsewhere and can't work out a
    /// colour there, so it gets one picture for light and one for dark.
    private static func symbol(_ name: String, size: Double, side: Double? = nil, in shade: Shade) -> UIImage {
        let both = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let color = UIColor(shade.color(in: style == .dark ? .dark : .light))
            both.register(draw(name, size: size, side: side ?? size * 1.4, color), with: UITraitCollection(userInterfaceStyle: style))
        }
        return both.image(with: .current)
    }

    private static func draw(_ name: String, size: Double, side: Double, _ color: UIColor) -> UIImage {
        let look = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let sign = UIImage(systemName: name, withConfiguration: look)?.withTintColor(color) else { return UIImage() }
        let scale = min(1, side / max(sign.size.width, sign.size.height))
        let (width, height) = (sign.size.width * scale, sign.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            sign.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        }
    }
}
