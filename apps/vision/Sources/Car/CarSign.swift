import CarPlay
import SwiftUI

/// The pictures on the car's screen, for light and dark.
@MainActor
enum CarSign {
    /// Stands for a film or a model there's no still of.
    static func sign(of showing: Showing) -> UIImage {
        let size = CGSize(width: 480, height: 300)
        let sign = draw(showing.symbol, size: 90, side: 160, .white)
        return UIGraphicsImageRenderer(size: size).image { _ in
            sign.draw(in: CGRect(x: (size.width - 160) / 2, y: (size.height - 160) / 2, width: 160, height: 160))
        }
    }

    // MARK: - The talk

    /// As on the watch: a disc that's largest while bb speaks. CarPlay takes 150 points.
    static func voice(_ state: CarPlan.Voice) -> UIImage {
        switch state {
        case .connecting: disc("ellipsis", 116, in: quiet)
        case .listening: disc("waveform", 128, in: .suggestion)
        case .speaking: disc("waveform", 150, in: .suggestion)
        case .muted: disc("microphone.slash.fill", 116, in: quiet)
        }
    }

    private static let quiet = Shade(Color(hex: 0x5B6B78), dark: Color(hex: 0x4A5865))

    private static func disc(_ name: String, _ size: Double, in shade: Shade) -> UIImage {
        both { style in
            let sign = draw(name, size: size * 0.36, side: size, .white)
            return UIGraphicsImageRenderer(size: CGSize(width: 150, height: 150)).image { context in
                let place = CGRect(x: (150 - size) / 2, y: (150 - size) / 2, width: size, height: size)
                UIColor(shade.color(in: style)).setFill()
                context.cgContext.fillEllipse(in: place)
                sign.draw(in: place)
            }
        }
    }

    /// The icon's blue and green, softly behind the talk.
    static let backdrop = both { style in
        let isDark = style == .dark
        let size = CGSize(width: 960, height: 540)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(Color(hex: isDark ? 0x07131D : 0xF1F7FB)).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let lights: [(UInt32, Double, Double)] =
                isDark
                ? [(0x0C4F82, 0.1, 0), (0x0A5C5A, 0.95, 0.25), (0x123A66, 0.5, 1.1)]
                : [(0x8CC8F2, 0.1, 0), (0x9FE3D6, 0.95, 0.25), (0xB9CDF5, 0.5, 1.1)]
            for (hex, x, y) in lights {
                let color = UIColor(Color(hex: hex))
                let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
                guard let light = CGGradient(colorsSpace: nil, colors: colors, locations: nil) else { continue }
                let middle = CGPoint(x: size.width * x, y: size.height * y)
                context.cgContext.drawRadialGradient(
                    light, startCenter: middle, startRadius: 0, endCenter: middle,
                    endRadius: size.width * 0.6, options: [])
            }
        }
    }

    // MARK: - On the bar

    /// CarPlay gives it the size and colour of its bar, and reads out Apple's name for the
    /// symbol, whatever label it has here.
    static func bar(_ name: String) -> UIImage {
        UIImage(systemName: name)?.withRenderingMode(.alwaysTemplate) ?? UIImage()
    }

    // MARK: - Whose it is

    /// The thread's picture or drawing, with the sign of what it wants at the corner.
    static func tile(_ look: ThreadLook, _ kind: Attention.Entry.Kind) -> UIImage {
        both { style in
            let size = CPListItem.maximumImageSize
            let side = min(size.width, size.height) * 0.86
            let tile = LookTile(look: look, side: side, sign: .init(symbol: kind.symbol, shade: kind.shade))
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, style)
            let renderer = ImageRenderer(content: tile)
            renderer.scale = 3
            return renderer.uiImage ?? UIImage()
        }
    }

    // MARK: - What to choose from

    /// A picture as large as the card, or the colour written as #RRGGBB. Where too much of
    /// the picture would be cut off, all of it is there, on the mean of its colours. With a name
    /// on it, it's darker below.
    static func card(_ picture: UIImage?, _ code: String?, _ size: CGSize, isNamed: Bool) -> UIImage {
        let whole = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(code.flatMap { Color(code: $0) } ?? Color(hex: 0x3A444D)).setFill()
            context.fill(whole)
            if let picture {
                let (wide, high) = (size.width / picture.size.width, size.height / picture.size.height)
                let (small, large) = (min(wide, high), max(wide, high))
                if small / large < 0.7 {
                    mean(picture).draw(in: whole.insetBy(dx: -size.width, dy: -size.height))
                    picture.draw(in: place(of: picture, small, in: size))
                } else {
                    picture.draw(in: place(of: picture, large, in: size))
                }
            }
            guard isNamed else { return }
            let shade = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.75).cgColor] as CFArray
            guard let foot = CGGradient(colorsSpace: nil, colors: shade, locations: nil) else { return }
            context.cgContext.drawLinearGradient(
                foot, start: CGPoint(x: 0, y: size.height * 0.45), end: CGPoint(x: 0, y: size.height),
                options: [])
        }
    }

    private static func place(of picture: UIImage, _ scale: Double, in size: CGSize) -> CGRect {
        let (width, height) = (picture.size.width * scale, picture.size.height * scale)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// One dot of all its colours, which is even once it's drawn large.
    private static func mean(_ picture: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let dot = CGRect(x: 0, y: 0, width: 1, height: 1)
        return UIGraphicsImageRenderer(size: dot.size, format: format).image { context in
            UIColor(Color(hex: 0x3A444D)).setFill()
            context.fill(dot)
            picture.draw(in: dot)
        }
    }

    // MARK: - For light and dark

    /// CarPlay draws it elsewhere and can't work out a colour there, so it gets one
    /// picture for light and one for dark.
    private static func both(_ picture: (ColorScheme) -> UIImage) -> UIImage {
        let both = UIImageAsset()
        both.register(picture(.light), with: UITraitCollection(userInterfaceStyle: .light))
        both.register(picture(.dark), with: UITraitCollection(userInterfaceStyle: .dark))
        return both.image(with: .current)
    }

    /// In the middle of a square.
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
