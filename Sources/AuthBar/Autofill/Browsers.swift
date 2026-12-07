/// Web browsers, by bundle identifier. In a browser, only a page can stand for a site.
enum Browsers {
    /// These only expose page content to other apps after being asked.
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    /// Not complete, and it need not be: a field inside a page never gets the app's key in
    /// any app. This list only keeps the rest of a browser (its address bar, or a window
    /// whose focus cannot be read) from getting a key that every page in it would share.
    static let all: Set<String> = chromium.union([
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "app.zen-browser.zen", "io.gitlab.librewolf-community", "org.torproject.torbrowser",
        "com.kagi.kagimac", "com.duckduckgo.macos.browser", "net.waterfox.waterfox",
    ])
}
