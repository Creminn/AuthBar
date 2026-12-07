import Foundation

/// Where a code is about to be typed: a web page's exact host (with its port when that is
/// not the usual one), or a desktop app.
enum SiteKey: Hashable {
    case host(String)
    case app(String)

    /// Nil when the field cannot be tied to a site. In a page: no host, or not https (a plain
    /// http page can be anyone on the network answering under the real name). Elsewhere:
    /// surroundings that could not be read, or a browser, since a page must never pass as its
    /// browser, whose key every page in it would share. Without a key nothing is remembered
    /// or offered.
    init?(snapshot: FieldSnapshot) {
        if snapshot.inWebContent {
            let host = AccountMatcher.normalized(snapshot.host ?? "")
            guard snapshot.scheme?.lowercased() == "https", !host.isEmpty else { return nil }
            // Another port on the same machine can be another program altogether.
            let port = snapshot.port.flatMap { $0 == 443 ? nil : $0 }
            self = .host(port.map { "\(host):\($0)" } ?? host)
        } else {
            let browser = snapshot.appOpensWebLinks || Browsers.all.contains(snapshot.bundleID)
            guard snapshot.ancestryComplete, !browser else { return nil }
            self = .app(snapshot.bundleID)
        }
    }

    /// App keys carry a prefix no host key has: a host's colon is only ever followed by a port number.
    var storageKey: String {
        switch self {
        case .host(let host): return host
        case .app(let bundleID): return "app:" + bundleID
        }
    }

    var displayName: String {
        switch self {
        case .host(let host): return host
        case .app(let bundleID): return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        }
    }
}

struct Candidate: Equatable {
    enum Kind { case remembered, guess }
    let account: Account
    let kind: Kind
}

/// Ranks accounts for a site. Built to refuse look-alikes: a guess needs the site's own
/// registrable name to equal the issuer, and is never made where anyone can get a name.
enum AccountMatcher {
    /// Second-level labels that act as part of the suffix under two-letter country domains.
    private static let countrySecondLevels: Set<String> = ["co", "com", "org", "net", "gov", "edu", "ac"]

    /// Suffixes under which strangers can register a name of their choice.
    private static let sharedHostingSuffixes = [
        "github.io", "gitlab.io", "herokuapp.com", "vercel.app", "netlify.app", "pages.dev", "workers.dev",
        "web.app", "firebaseapp.com", "appspot.com", "azurewebsites.net", "cloudfront.net", "amazonaws.com",
        "blogspot.com", "ngrok.io", "ngrok-free.app",
    ]

    static func normalized(_ host: String) -> String {
        let lower = host.lowercased()
        return lower.hasSuffix(".") ? String(lower.dropLast()) : lower
    }

    /// Approximated without a public-suffix list. Nil for IP addresses and single-label hosts.
    static func registrableDomain(of host: String) -> String? {
        let labels = normalized(host).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2, !labels.contains(""), let top = labels.last, !top.allSatisfy(\.isNumber) else { return nil }
        let take = labels.count >= 3 && top.count == 2 && countrySecondLevels.contains(labels[labels.count - 2]) ? 3 : 2
        return labels.suffix(take).joined(separator: ".")
    }

    static func isSharedHosting(_ host: String) -> Bool {
        let host = normalized(host)
        return sharedHostingSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Accounts already used on this site (in `remembered` order), then guesses in `accounts` order.
    static func candidates(for site: SiteKey, accounts: [Account], remembered: [UUID]) -> [Candidate] {
        let byID = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var listed = Set<UUID>()
        var result = remembered.compactMap { id in listed.insert(id).inserted ? byID[id] : nil }
            .map { Candidate(account: $0, kind: .remembered) }
        guard case .host(let key) = site, let host = key.split(separator: ":").first.map(String.init),
              !isSharedHosting(host),
              let label = registrableDomain(of: host)?.split(separator: ".").first.map(String.init) else { return result }
        result += accounts.filter { !listed.contains($0.id) && issuer($0.issuer, names: label) }
            .map { Candidate(account: $0, kind: .guess) }
        return result
    }

    /// Equality only: the whole issuer squashed together, or its first word.
    private static func issuer(_ issuer: String, names label: String) -> Bool {
        let words = OTPFieldDetector.fold(issuer).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first else { return false }
        return label == words.joined() || label == first
    }
}
