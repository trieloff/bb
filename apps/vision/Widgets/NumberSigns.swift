#if os(iOS) && !targetEnvironment(macCatalyst)
    import SwiftUI

    // Signs that hold their number. iOS keeps a Live Activity's views as an archive and may refuse
    // one that blends, so what's open in them is cut out by masks, and the numbers are in the
    // colour of the ground.

    /// How many wait, in a bubble.
    struct NumberBubble: View {
        let number: Int
        /// Of the sign, as of a font.
        let size: Double
        let ground: Shade
        let ink: Shade
        /// With the screen always on, only its outline is lit.
        var isHollow = false

        var body: some View {
            Image(systemName: isHollow ? "bubble" : "bubble.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(ground)
                .overlay {
                    SignNumber(number: number, size: size * (isHollow ? 0.66 : 0.76))
                        .foregroundStyle(isHollow ? ground : ink)
                        // Its tail is below.
                        .offset(y: -size * 0.075)
                }
                .fixedSize()
                // Without the room a line has around it.
                .frame(height: size * 1.06)
        }
    }

    /// How many are at work, in a gear.
    struct NumberGear: View {
        let number: Int
        let size: Double

        var body: some View {
            Image(systemName: "gearshape.fill")
                .font(.system(size: size, weight: .semibold))
                .mask { Opening(width: size * 0.7, height: size * 0.7).fill(style: .init(eoFill: true)) }
                .overlay { SignNumber(number: number, size: size * 0.52) }
                .fixedSize()
        }
    }

    /// A count on a disc at the corner of its sign.
    struct NumberDisc: View {
        let number: Int
        let sign: Image
        let size: Double
        let signShade: Shade
        let ground: Shade
        let ink: Shade

        var body: some View {
            let digits = Double(String(number).count)
            let height = size * 0.96
            let width = max(height, size * (0.46 * digits + 0.44))
            // How much of the sign is behind it.
            let (x, y) = (size * 0.2, size * 0.4)
            let gap = size * 0.08
            sign.font(.system(size: size * 0.86, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(signShade)
                .mask {
                    Opening(
                        width: width + gap * 2, height: height + gap * 2,
                        corner: CGPoint(x: size - x - gap, y: size - y - gap)
                    )
                    .fill(style: .init(eoFill: true))
                }
                .padding(.trailing, width - x)
                .padding(.bottom, height - y)
                .overlay(alignment: .bottomTrailing) {
                    Capsule().fill(ground).frame(width: width, height: height)
                        .overlay {
                            Text(number, format: .number.grouping(.never))
                                .font(.system(size: size * 0.74, weight: .bold)).monospacedDigit()
                                .foregroundStyle(ink)
                                .contentTransition(.numericText())
                                .fixedSize()
                        }
                }
                .fixedSize()
        }
    }

    /// Each digit more is smaller, for the same room.
    private struct SignNumber: View {
        let number: Int
        let size: Double

        var body: some View {
            Text(number, format: .number.grouping(.never))
                .font(.system(size: size * (number > 99 ? 0.6 : number > 9 ? 0.84 : 1), weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize()
        }
    }

    /// All there is around a hole with round ends: in the middle, or from a corner on.
    private struct Opening: Shape {
        let width: Double
        let height: Double
        var corner: CGPoint?

        nonisolated func path(in rect: CGRect) -> Path {
            let origin = corner ?? CGPoint(x: rect.midX - width / 2, y: rect.midY - height / 2)
            return Path { path in
                path.addRect(rect)
                path.addRoundedRect(
                    in: CGRect(origin: origin, size: CGSize(width: width, height: height)),
                    cornerSize: CGSize(width: height / 2, height: height / 2), style: .circular)
            }
        }
    }
#endif
