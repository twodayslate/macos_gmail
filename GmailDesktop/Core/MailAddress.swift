import Foundation

/// RFC 6068 mailto data. This only creates a draft; it never sends mail.
nonisolated struct MailAddress: Equatable, Sendable {
    var to: String = ""
    var cc: String = ""
    var bcc: String = ""
    var subject: String = ""
    var body: String = ""

    init() {}

    init?(url: URL) {
        guard url.scheme?.lowercased() == "mailto",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == nil else { return nil }
        to = Self.singleLine(components.path)
        for item in components.queryItems ?? [] {
            guard let value = item.value else { continue }
            switch item.name.lowercased() {
            case "to": to = [to, Self.singleLine(value)].filter { !$0.isEmpty }.joined(separator: ",")
            case "cc": cc = [cc, Self.singleLine(value)].filter { !$0.isEmpty }.joined(separator: ",")
            case "bcc": bcc = [bcc, Self.singleLine(value)].filter { !$0.isEmpty }.joined(separator: ",")
            case "subject": subject = Self.singleLine(value)
            case "body": body = value
            default: break
            }
        }
    }

    var composeURL: URL {
        var components = URLComponents(string: "https://mail.google.com/mail/u/0/")!
        components.queryItems = [URLQueryItem(name: "view", value: "cm"), URLQueryItem(name: "fs", value: "1")]
        for (name, value) in [("to", to), ("cc", cc), ("bcc", bcc), ("su", subject), ("body", body)] where !value.isEmpty {
            components.queryItems?.append(URLQueryItem(name: name, value: value))
        }
        return components.url!
    }

    private static func singleLine(_ value: String) -> String {
        value.components(separatedBy: .newlines).joined()
    }
}

nonisolated enum Mailbox: String, CaseIterable, Identifiable, Sendable {
    case inbox, starred, snoozed, important, sent, drafts, all, spam, trash
    case social, promotions, updates, forums
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .inbox: "Inbox"
        case .starred: "Starred"
        case .snoozed: "Snoozed"
        case .important: "Important"
        case .sent: "Sent Mail"
        case .drafts: "Drafts"
        case .all: "All Mail"
        case .spam: "Spam"
        case .trash: "Trash"
        case .social: "Social"
        case .promotions: "Promotions"
        case .updates: "Updates"
        case .forums: "Forums"
        }
    }
    var fragment: String {
        switch self {
        case .social, .promotions, .updates, .forums: "category/\(rawValue)"
        case .important: "imp"
        default: rawValue
        }
    }
    var url: URL { URL(string: "https://mail.google.com/mail/u/0/#\(fragment)")! }
}

nonisolated enum NavigationPolicy {
    static func isGoogleWorkspace(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return ["mail.google.com", "accounts.google.com", "chat.google.com", "meet.google.com", "contacts.google.com", "calendar.google.com", "drive.google.com", "docs.google.com", "keep.google.com", "tasks.google.com", "workspace.google.com"].contains(host)
    }
    static func isMail(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == "mail.google.com"
    }
    static func canOpenExternally(_ url: URL) -> Bool {
        ["https", "http", "tel", "facetime", "facetime-audio"].contains(url.scheme?.lowercased() ?? "")
    }
    static func safeFilename(_ suggested: String) -> String {
        let leaf = (suggested as NSString).lastPathComponent
        let clean = leaf.components(separatedBy: .controlCharacters).joined()
        return clean.isEmpty || clean == "." || clean == ".." ? "Download" : clean
    }
}

