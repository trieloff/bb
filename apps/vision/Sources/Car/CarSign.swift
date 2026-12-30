import CarPlay
import SwiftUI

/// The pictures on the car's screen, for light and dark.
@MainActor
enum CarSign {
    /// Stands for a film or a model there's no still of.
    static func sign(of showing: Showing) -> UIImage {
        let size = CGSize(width: 480, height: 300)
        let look = UIImage.SymbolConfiguration(pointSize: 90, weight: .semibold)
        let sign = UIImage(systemName: showing.symbol, withConfiguration: look)?.withTintColor(.white)
        return UIGraphicsImageRenderer(size: size).image { _ in
            guard let sign else { return }
            sign.draw(at: CGPoint(x: (size.width - sign.size.width) / 2, y: (size.height - sign.size.height) / 2))
        }
    }

    // MARK: - The talk

    static func voice(_ state: CarPlan.Voice, _ frames: [UIImage]) -> UIImage {
        guard frames.count > 1 else { return frames.first ?? UIImage() }
        return UIImage.animatedImage(with: frames, duration: state.orb.loop) ?? frames[0]
    }

    /// Its pixels are there only while somebody draws it.
    nonisolated static func unpacked(_ data: Data) -> UIImage? {
        CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldCache: false] as CFDictionary) }
            .map { UIImage(cgImage: $0, scale: 2, orientation: .up) }
    }

    /// - Parameter isStill: for only the one in which it says most.
    nonisolated static func files(of state: CarPlan.Voice, in folder: String, isStill: Bool) -> [URL] {
        let all = (Bundle.main.urls(forResourcesWithExtension: "heic", subdirectory: folder) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("\(state.rawValue)-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return isStill && !all.isEmpty ? [all[Int(state.orb.still * Double(all.count))]] : all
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
}
