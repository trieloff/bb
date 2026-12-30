import SwiftUI

/// What an agent needs from the person's keys and passwords, and where it goes.
struct SecretsContent: View {
    let form: ThreadAsk.Secrets.Form

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(form.fields) { field in
                VStack(alignment: .leading, spacing: 2) {
                    if let description = field.description {
                        Text(description).font(.headline)
                        SecretName(field.name).foregroundStyle(Shade.softWords)
                    } else {
                        Text(field.name).font(.code(.headline, isStrong: true))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let purpose = form.purpose { Text(purpose).font(.subheadline) }
            Label {
                Text(place).lineLimit(1).truncationMode(.middle)
            } icon: {
                Image(systemName: "document.badge.arrow.up")
            }
            .font(.footnote)
            .foregroundStyle(Shade.softWords)
            .accessibilityLabel("Goes to \(place)")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var place: String {
        [form.destination.machine, form.destination.path].compactMap { $0 }.joined(separator: ": ")
    }
}

private struct SecretName: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View { Text(name).font(.code(.caption)) }
}
