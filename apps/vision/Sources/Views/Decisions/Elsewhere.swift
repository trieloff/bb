import SwiftUI

/// The signs of the devices something is for.
struct DeviceSigns: View {
    let devices: [Device]

    /// As wide as the widest, for those below each other to stand in one column.
    @ScaledMetric(relativeTo: .footnote) private var width = 18.0

    var body: some View {
        if !devices.isEmpty {
            HStack(spacing: 4) {
                ForEach(devices, id: \.self) { Image(systemName: $0.symbol) }
            }
            .font(.footnote)
            .foregroundStyle(Shade.softWords)
            .frame(minWidth: width)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(devices.map(\.name).formatted(.list(type: .or)))
        }
    }
}

/// How much is only for other devices. It folds out, as some of it may be done already.
struct ElsewhereFold: View {
    @Bindable var focus: InboxFocus

    private var devices: [Device] {
        let known = Set(focus.elsewhere.flatMap(\.devices))
        return Device.allCases.filter(known.contains)
    }

    var body: some View {
        let count = focus.elsewhere.count
        let words = count == 1 ? "1 on another device" : "\(count) on other devices"
        Button {
            withAnimation(.unlessStill()) { focus.showsElsewhere.toggle() }
        } label: {
            HStack(spacing: 8) {
                DeviceSigns(devices: devices)
                Text(words)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.caption.bold())
                    .rotationEffect(.degrees(focus.showsElsewhere ? 180 : 0))
            }
            .foregroundStyle(Shade.softWords)
            .padding(.horizontal, 8)
            .frame(minHeight: InboxSize.target)
            .contentShape(.rect(cornerRadius: 16))
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(words): \(devices.map(\.name).formatted(.list(type: .and)))")
        .accessibilityValue(focus.showsElsewhere ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("elsewhere")
    }
}

/// The same with what's in it, where there's no list around it.
struct ElsewhereBelow: View {
    let focus: InboxFocus

    var body: some View {
        if !focus.elsewhere.isEmpty {
            VStack(spacing: 8) {
                ElsewhereFold(focus: focus)
                if focus.showsElsewhere {
                    VStack(spacing: 0) {
                        ForEach(focus.elsewhere) { entry in
                            if entry.id != focus.elsewhere.first?.id { Divider().padding(.leading, 50) }
                            LooseEndRow(focus: focus, entry: entry).padding(.horizontal, 16)
                        }
                    }
                    .padding(.vertical, 6)
                    .background(Shade.paper, in: .rect(cornerRadius: 22, style: .continuous))
                }
            }
        }
    }
}
