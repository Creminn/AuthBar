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
    ] + compounds(of: ["otp", "totp", "mfa", "tfa", "2fa"])
    private static let weak = ["code", "kod", "kodu", "token", "pin"]
    /// The field is for something else.
    private static let negative = ["search", "email", "zip", "postal", "promo", "coupon", "captcha", "card", "cvv", "cvc"]
    /// The code comes by text message, unless the wording names an authenticator
    /// ("the authenticator app on your phone").
    private static let sentToPhone = ["phone", "sms"]
    private static let authenticator = ["authenticator", "totp"] + compounds(of: ["totp"])
    /// Codes found on 2FA pages that are not the one AuthBar has. They only stop a weak clue.
    private static let otherCodes = ["recovery", "backup", "country"]
    private static let codeBoxCounts = 4...8

    /// Identifiers written as one word (`otpcode`, `mfatoken`).
    private static func compounds(of prefixes: [String]) -> [String] {
        prefixes.flatMap { prefix in ["code", "token", "input", "field", "pin"].map { prefix + $0 } }
    }

    static func isCodeField(_ f: FieldSnapshot) -> Bool {
        guard eligibleRoles.contains(f.role), f.subrole != "AXSearchField" else { return false }
        let own = phrase(([f.domID, f.placeholder, f.label, f.help] + f.domClasses.map(Optional.some)).compactMap { $0 })
        if contains(own, anyOf: negative) { return false }
        if contains(own, anyOf: sentToPhone), !contains(own, anyOf: authenticator) { return false }
        if contains(own, anyOf: strong) { return true }
        // A password field needs to say it wants a code; a hint from the page is not enough.
        if f.isSecure || contains(own, anyOf: otherCodes) { return false }
        let looksLikeCode = contains(own, anyOf: weak) || codeBoxCounts.contains(f.rowBoxCount)
        return looksLikeCode && contains(phrase([f.pageTitle, f.pagePath].compactMap { $0 }), anyOf: strong)
    }

    /// Words of `text`: split on punctuation and camelCase, folded, trailing digits dropped
    /// (`otp1` reads as `otp`). Turkish endings on "kodu" are dropped (`kodunuzu` reads as `kodu`).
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
        return words.map(normalized)
    }

    /// Whole runs of letters and digits, not split on camelCase: `TOTPcode` is one word here.
    static func runs(_ text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { normalized(String($0)) }
    }

    private static func normalized(_ word: String) -> String {
        let folded = fold(word)
        let trimmed = String(folded.reversed().drop(while: \.isNumber).reversed())
        let base = trimmed.isEmpty ? folded : trimmed
        return base.hasPrefix("kodu") ? "kodu" : base
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// Tokens joined with single spaces and padded, so whole-word terms can be found with
    /// `contains`. The unsplit runs follow, each on its own, so they never form a phrase.
    private static func phrase(_ texts: [String]) -> String {
        " " + texts.flatMap(tokens).joined(separator: " ") + " | " + texts.flatMap(runs).joined(separator: " | ") + " "
    }

    private static func contains(_ phrase: String, anyOf terms: [String]) -> Bool {
        terms.contains { phrase.contains(" \($0) ") }
    }
}
