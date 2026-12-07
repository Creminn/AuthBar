import Foundation

/// What AuthBar knows about the focused text element in another app. Deliberately holds
/// only descriptive facts: never the field's contents.
struct FieldSnapshot: Equatable {
    var role: String
    var subrole: String? = nil
    var domID: String? = nil
    var domClasses: [String] = []
    var placeholder: String? = nil
    /// Title, description and the text of the element that labels the field.
    var label: String? = nil
    var help: String? = nil
    /// Accessibility screen coordinates: origin at the top left of the primary display.
    var frame: CGRect? = nil
    /// Equal-sized text fields on the same row, this one included. Six for a six-box code input.
    var rowBoxCount: Int = 0
    /// True when the field sits inside a web page (in a browser or any app that embeds one).
    var inWebContent: Bool = false
    /// False when the field is nested too deep to tell what surrounds it.
    var ancestryComplete: Bool = true
    /// The page address's scheme (`https`); nil outside web content.
    var scheme: String? = nil
    /// Page host; nil outside web content, and for pages without one (`about:srcdoc`, `data:`, files).
    var host: String? = nil
    /// The port in the page's address, when it names one.
    var port: Int? = nil
    var pagePath: String? = nil
    /// The page's title, or the window's title outside web content.
    var pageTitle: String? = nil
    /// True when the app is registered to open web links: a browser, on the list or not.
    var appOpensWebLinks: Bool = false
    var bundleID: String

    var isSecure: Bool { subrole == "AXSecureTextField" }
}
