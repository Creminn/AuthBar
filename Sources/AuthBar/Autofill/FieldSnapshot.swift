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
    /// Page host; nil outside web content.
    var host: String? = nil
    var pagePath: String? = nil
    /// The page's title, or the window's title outside web content.
    var pageTitle: String? = nil
    var bundleID: String

    var isSecure: Bool { subrole == "AXSecureTextField" }
}
