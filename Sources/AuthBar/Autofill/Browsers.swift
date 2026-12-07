import CoreServices
import Foundation

/// Web browsers, by bundle identifier. In a browser, only a page can stand for a site.
enum Browsers {
    /// True when the app at `bundleURL` is registered with the system to open https links.
    /// That is what makes an app a browser, whether or not it is on the list below.
    static func opensWebLinks(_ bundleURL: URL?) -> Bool {
        guard let bundleURL, let link = URL(string: "https://example.com"),
              let handlers = LSCopyApplicationURLsForURL(link as CFURL, .all)?.takeRetainedValue() as? [URL] else { return false }
        let path = bundleURL.resolvingSymlinksInPath().path
        return handlers.contains { $0.resolvingSymlinksInPath().path == path }
    }

    /// These only expose page content to other apps after being asked.
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    /// Not complete, and it need not be: a field inside a page never gets the app's key in
    /// any app, and `opensWebLinks` catches browsers that are not listed. Together they keep
    /// the rest of a browser (its address bar, or a window whose focus cannot be read) from
    /// getting a key that every page in it would share.
    static let all: Set<String> = chromium.union([
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "app.zen-browser.zen", "io.gitlab.librewolf-community", "org.torproject.torbrowser",
        "com.kagi.kagimac", "com.duckduckgo.macos.browser", "net.waterfox.waterfox",
    ])
}
