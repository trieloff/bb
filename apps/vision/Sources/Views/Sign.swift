import Signs
import SwiftUI

extension Image {
    /// One of the system's symbols, of GitHub's or of SF Giant's. VoiceOver has no name for the
    /// last two, so there are always words beside them.
    init(sign name: String, variableValue: Double? = nil) {
        if let sign = GitHubSign(rawValue: name) {
            self.init(sign)
        } else if let sign = GiantSign(rawValue: name) {
            self = sign.image
        } else {
            self.init(systemName: name, variableValue: variableValue)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: some StringProtocol, sign: String) {
        self.init {
            Text(title)
        } icon: {
            Image(sign: sign)
        }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: some StringProtocol, sign: String, action: @escaping @MainActor () -> Void) {
        self.init(action: action) { Label(title, sign: sign) }
    }
}

extension UIImage {
    convenience init?(sign name: String) {
        if GitHubSign(rawValue: name) != nil {
            self.init(named: name)
        } else if let sign = GiantSign(rawValue: name) {
            self.init(named: sign.asset, in: GiantSign.bundle, with: nil)
        } else {
            self.init(systemName: name)
        }
    }
}
