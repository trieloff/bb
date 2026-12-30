import SwiftUI

/// What a server or a registry answered.
struct AnswerLook: View {
    let call: AgentCall
    let look: CallLook.Answer
    let scale: Double
    let open: () -> Void

    var body: some View {
        let isPackage = look.host == "npmjs.com"
        LookFrame(
            call: call, symbol: isPackage ? "shippingbox" : "globe", title: isPackage ? "Package" : look.method == "GET" ? "Asked" : "Sent",
            called: isPackage ? "Asked about a package" : "Asked a server", note: LookNote(length: call.length),
            spoken: ([isPackage ? look.path : look.host, look.status.map(String.init)].compactMap(\.self)
                + look.fields.map { "\($0.name) \($0.value)" }).joined(separator: ", "),
            open: open
        ) {
            LookColumns(scale: scale) {
                if let status = look.status {
                    Rectangle().fill(look.shade.opacity(0.13)).overlay {
                        Text(verbatim: "\(status)").font(.title.bold()).monospacedDigit().foregroundStyle(look.shade)
                            .lineLimit(1).minimumScaleFactor(0.5).padding(8)
                    }
                } else {
                    LookSign(symbol: isPackage ? "shippingbox" : "globe", shade: .link)
                }
            } words: {
                Text(isPackage ? look.path : look.host).font(.subheadline.bold()).lineLimit(2).truncationMode(.middle)
                if !isPackage, look.path != "/" {
                    Text(look.path).font(.code(.caption)).foregroundStyle(Shade.softWords).lineLimit(2).truncationMode(.middle)
                }
                ForEach(look.fields, id: \.name) { field in
                    Text("\(Text(field.name).foregroundStyle(Shade.softWords)) \(Text(field.value).bold())")
                        .font(.footnote).lineLimit(1)
                }
            }
        }
    }
}

extension CallLook.Answer {
    var shade: Shade {
        switch status ?? 200 {
        case ..<300: .pullOpen
        case ..<400: .link
        default: .alarming
        }
    }
}

/// A file that was fetched.
struct DownloadLook: View {
    let call: AgentCall
    let look: CallLook.Download
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: "arrow.down.circle", title: "Downloaded", note: LookNote(length: call.length),
            spoken: "\(look.name) from \(look.host)", open: open
        ) {
            LookColumns(scale: scale) {
                LookSign(symbol: "arrow.down.document", shade: .link)
            } words: {
                Text(look.name).font(.subheadline.bold()).lineLimit(3).truncationMode(.middle)
                Text(look.host).font(.footnote).foregroundStyle(Shade.softWords).lineLimit(1)
            }
        }
    }
}
