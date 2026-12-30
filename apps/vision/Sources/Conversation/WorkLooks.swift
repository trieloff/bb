import SwiftUI

/// How a build went, or what a linter found.
struct BuildLook: View {
    let call: AgentCall
    let look: CallLook.Build
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: look.of.symbol, title: look.of.title, note: LookNote(length: call.length),
            spoken: ([look.sum] + look.problems.map { "\($0.place): \($0.text)" }).joined(separator: ", "), open: open
        ) {
            LookColumns(scale: scale) {
                if look.count > 0 {
                    Rectangle().fill(look.shade.opacity(0.13)).overlay {
                        Text(look.count, format: .number)
                            .font(.largeTitle.bold())
                            .foregroundStyle(look.shade)
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .padding(8)
                    }
                } else {
                    LookSign(symbol: look.isFailed ? "xmark" : "checkmark", shade: look.shade)
                }
            } words: {
                Text(look.sum).font(.subheadline.bold())
                ForEach(look.problems.indices, id: \.self) { index in
                    let problem = look.problems[index]
                    VStack(alignment: .leading, spacing: 1) {
                        Text(problem.place).font(.code(.caption)).lineLimit(1).truncationMode(.middle)
                        Text(problem.text).font(.footnote).foregroundStyle(Shade.softWords)
                            .lineLimit(look.problems.count == 1 ? 4 : 2)
                    }
                }
            }
        }
    }
}

extension CallLook.Build {
    var count: Int { errors > 0 ? errors : warnings }

    /// "2 errors, 1 warning"
    var sum: String {
        let parts = [
            errors == 0 ? nil : errors == 1 ? "1 error" : "\(errors) errors",
            warnings == 0 ? nil : warnings == 1 ? "1 warning" : "\(warnings) warnings",
        ].compactMap(\.self)
        return parts.isEmpty ? (isFailed ? "Failed" : "Passed") : parts.joined(separator: ", ")
    }

    var shade: Shade { isFailed ? .alarming : warnings > 0 ? .warning : .pullOpen }
}

extension CallLook.Build.Subject {
    var title: String {
        switch self {
        case .build: "Build"
        case .lint: "Lint"
        case .types: "Types"
        }
    }

    var symbol: String { CallSign.symbols[self == .build ? "build" : "tidy"] ?? "hammer" }
}

extension LookNote {
    init?(length: Duration?) {
        guard let length else { return nil }
        self.init(
            text: length.formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
}

/// The first lines of a file an agent read, or what a skill is for.
struct ReadingLook: View {
    let call: AgentCall
    let look: CallLook.File
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: look.skill == nil ? "text.document" : "book.closed",
            title: look.skill == nil ? look.name : "Skill",
            called: look.skill == nil ? "Read \(look.name)" : "Read a skill",
            note: look.others.isEmpty ? nil : .init(text: "\(look.others.count) more"),
            spoken: ([look.skill, look.about].compactMap(\.self) + look.others.map(CallLook.File.name)).joined(separator: ", "),
            open: open
        ) {
            if let skill = look.skill {
                LookColumns(scale: scale) {
                    LookSign(symbol: "book.closed", shade: .link)
                } words: {
                    Text(skill).font(.subheadline.bold()).lineLimit(2)
                    if let about = look.about { Text(about).font(.footnote).foregroundStyle(Shade.softWords) }
                }
            } else {
                CodeFace(code: .init(path: look.path, from: look.from, lines: look.lines)).padding(8)
            }
        }
    }
}

extension CallLook.File {
    static func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }
    var name: String { Self.name(path) }
}

/// A secret by its name. What it is stays where it's kept.
struct SecretLook: View {
    let call: AgentCall
    let look: CallLook.Secret
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: "key", title: title, called: "\(title) a secret",
            spoken: [look.name, look.vault].compactMap(\.self).joined(separator: ", "), open: open
        ) {
            LookColumns(scale: scale) {
                LookSign(symbol: "key", shade: .pullQueued)
            } words: {
                Text(look.name).font(.subheadline.bold()).lineLimit(3)
                if let vault = look.vault {
                    Text(vault).font(.footnote).foregroundStyle(Shade.softWords).lineLimit(2)
                }
                if look.did != .deleted { Text(verbatim: "••••••••").foregroundStyle(Shade.softWords) }
            }
        }
    }

    private var title: String {
        switch look.did {
        case .read: "Read"
        case .saved: "Saved"
        case .deleted: "Deleted"
        }
    }
}

/// Questions of customers an agent read.
struct TicketsLook: View {
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .subheadline) private var side = 32.0
    let call: AgentCall
    let look: CallLook.Tickets
    let open: () -> Void

    var body: some View {
        let isOne = look.items.count == 1
        LookFrame(
            call: call, symbol: "message", title: isOne ? "Read" : "Questions",
            called: isOne ? "Read a question" : "Read \(look.count) questions",
            note: isOne ? nil : .init(text: String(look.count)),
            spoken: look.items.prefix(3).map { [$0.customer, $0.title].compactMap(\.self).joined(separator: ": ") }
                .joined(separator: "; "),
            lead: isOne ? look.items.first?.url.map { url in { openURL(url) } } : nil, open: open
        ) {
            if isOne, let ticket = look.items.first {
                one(ticket)
            } else {
                LookRows(items: look.items, count: look.count) { ticket in
                    HStack(spacing: 8) {
                        Image(systemName: ticket.isResolved == true ? "checkmark.circle" : "circle")
                            .foregroundStyle(ticket.shade)
                        Text(ticket.title).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        if let customer = ticket.customer {
                            Text(customer).font(.caption).foregroundStyle(Shade.softWords).frame(maxWidth: 90, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func one(_ ticket: CallLook.Tickets.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Text((ticket.customer ?? ticket.platform).prefix(1).uppercased())
                    .font(.headline)
                    .foregroundStyle(Shade.link)
                    .frame(width: side, height: side)
                    .background(Shade.linkGround, in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 0) {
                    if let customer = ticket.customer { Text(customer).font(.subheadline.bold()) }
                    Text(ticket.place).font(.caption).foregroundStyle(Shade.softWords)
                }
                .lineLimit(1)
            }
            Text(ticket.title).font(.subheadline).lineLimit(ticket.isResolved == nil ? 5 : 3)
            if let isResolved = ticket.isResolved {
                Text(isResolved ? "Resolved" : ticket.isUrgent ? "Urgent" : "Open")
                    .font(.footnote.bold()).foregroundStyle(ticket.shade)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension CallLook.Tickets.Item {
    /// "Slack · #kiosk"
    fileprivate var place: String {
        [platform.capitalized, channel.map { "#\($0)" }].compactMap(\.self).joined(separator: " · ")
    }

    fileprivate var shade: Shade { isResolved == true ? .going : isUrgent ? .alarming : .pullQueued }
}
