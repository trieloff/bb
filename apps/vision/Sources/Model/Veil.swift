import Foundation

/// Takes passwords, keys and tokens out of words that leave the app for somebody else. An
/// agent's command may have one in it, and so may an error. It rather takes too much.
enum Veil {
    static let mark = "•••"

    /// A value, in quotes or not. One that only names a variable gives nothing away.
    private static let value = #"(?!["']?\$)(?:"[^"\n]*"|'[^'\n]*'|[^\s"'&;,]+)"#
    private static let names =
        "(?:password|passwd|passphrase|pwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|credential)s?"

    /// What to look for, and what stays of it.
    private static let rules: [(NSRegularExpression, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#, mark),
        // In an address: https://name:password@host, or a token instead of the name.
        (#"(://[^\s/:@]*:)[^\s/@]+(@)"#, "$1\(mark)$2"),
        (#"(://)[^\s/:@]{16,}(@)"#, "$1\(mark)$2"),
        (#"(hooks\.slack\.com/services/|/api/webhooks/)[^\s"']+"#, "$1\(mark)"),
        // Authorization: Bearer …
        (#"(?i)(\bauthorization["']?\s*[:=]\s*+["']?+(?:(?:bearer|basic|token|digest)\s++)?+)(?!\$)[^\s"']+"#, "$1\(mark)"),
        (#"(?i)(\bbearer\s+)(?=[^\s"']*\d)[^\s"'$]{8,}"#, "$1\(mark)"),
        // NAME_TOKEN=…, "password": …, --api-key …
        (#"(?i)([\w-]*\#(names)[\w-]*["']?\s*[:=]\s*+)\#(value)"#, "$1\(mark)"),
        (#"(?i)((?<![\w-])--?[\w-]*\#(names)[\w-]*\s++)(?!-)\#(value)"#, "$1\(mark)"),
        (#"((?<!\S)(?:-u|--user)[\s=]*+["']?+[^\s:"']+:)[^\s"']+"#, "$1\(mark)"),
        (#"(\b(?:mysql\w*|sshpass|docker login|podman login)\b[^\n|;&]*?\s-p\s*+)\#(value)"#, "$1\(mark)"),
        // Those that say what they are.
        (
            #"\b(?:gh[pousr]_|github_pat_|glpat-|sk[-_]|pk_|rk_|xox[a-z]-|xapp-|AKIA|ASIA|AIza|ya29\.|npm_|hf_|dop_v1_|SG\.|whsec_|shpat_|eyJ)(?=[\w.=-]*\d)[\w.=-]{12,}"#,
            mark
        ),
        // Long and at random. What follows a slash is the address of something.
        (#"(?<![\w+/=.-])(?=[\w+=-]*[a-z])(?=[\w+=-]*[A-Z])(?=[\w+=-]*\d)[\w+=-]{32,}"#, mark),
    ].map { pattern, rest in
        // They're all written here, and a test goes through them.
        (try! NSRegularExpression(pattern: pattern), rest)
    }

    static func over(_ text: String) -> String {
        rules.reduce(text) { text, rule in
            rule.0.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text), withTemplate: rule.1)
        }
    }
}
