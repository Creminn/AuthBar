import Foundation

/// Decides from a field's descriptive facts whether it is asking for a 2FA code.
/// Clue lists are folded: lowercase, no diacritics. Tune them here.
enum OTPFieldDetector {
    static let eligibleRoles: Set<String> = ["AXTextField", "AXComboBox"]

    private static let strong = [
        "otp", "totp", "2fa", "mfa", "one time", "onetime", "two factor", "twofactor", "two step", "twostep",
        "verification code", "verificationcode", "auth code", "authcode", "authentication code",
        "authenticator", "security code",
        "dogrulama kodu", "dogrulama", "tek kullanimlik", "guvenlik kodu", "onay kodu",
    ]
    private static let weak = ["code", "kod", "kodu", "token", "pin"]
    private static let negative = [
        "search", "email", "phone", "zip", "postal", "promo", "coupon", "captcha", "card", "cvv", "cvc", "sms",
    ]
    private static let codeBoxCounts = 4...8

    static func isCodeField(_ f: FieldSnapshot) -> Bool {
        guard eligibleRoles.contains(f.role), f.subrole != "AXSearchField" else { return false }
        let own = phrase(([f.domID, f.placeholder, f.label, f.help] + f.domClasses.map(Optional.some)).compactMap { $0 })
        if contains(own, anyOf: negative) { return false }
        if contains(own, anyOf: strong) { return true }
        // A password field needs to say it wants a code; a hint from the page is not enough.
        if f.isSecure { return false }
        let looksLikeCode = contains(own, anyOf: weak) || codeBoxCounts.contains(f.rowBoxCount)
        return looksLikeCode && contains(phrase([f.pageTitle, f.pagePath].compactMap { $0 }), anyOf: strong)
    }

    /// Words of `text`: split on punctuation and camelCase, folded, trailing digits dropped
    /// (`otp1` reads as `otp`).
    static func tokens(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            guard c.isLetter || c.isNumber else {
                if !current.isEmpty { words.append(current); current = "" }
                continue
            }
            if let prev = current.last, c.isUppercase {
                let nextIsLower = i + 1 < chars.count && chars[i + 1].isLowercase
                if prev.isLowercase || (prev.isUppercase && nextIsLower) {
                    words.append(current); current = ""
                }
            }
            current.append(c)
        }
        if !current.isEmpty { words.append(current) }
        return words.map(fold).map { word in
            let trimmed = String(word.reversed().drop(while: \.isNumber).reversed())
            return trimmed.isEmpty ? word : trimmed
        }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// Tokens joined with single spaces and padded, so whole-word terms can be found with `contains`.
    private static func phrase(_ texts: [String]) -> String {
        " " + texts.flatMap(tokens).joined(separator: " ") + " "
    }

    private static func contains(_ phrase: String, anyOf terms: [String]) -> Bool {
        terms.contains { phrase.contains(" \($0) ") }
    }
}
