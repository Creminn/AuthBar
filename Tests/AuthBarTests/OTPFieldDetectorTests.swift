import XCTest
@testable import AuthBar

final class OTPFieldDetectorTests: XCTestCase {
    private func field(id: String? = nil, classes: [String] = [], placeholder: String? = nil, label: String? = nil,
                       subrole: String? = nil, role: String = "AXTextField", rowBoxes: Int = 0,
                       title: String? = nil, path: String? = nil) -> FieldSnapshot {
        FieldSnapshot(role: role, subrole: subrole, domID: id, domClasses: classes, placeholder: placeholder,
                      label: label, rowBoxCount: rowBoxes, pagePath: path, pageTitle: title,
                      bundleID: "com.google.Chrome")
    }

    private func detects(_ f: FieldSnapshot) -> Bool { OTPFieldDetector.isCodeField(f) }

    func testStrongClueInID() {
        XCTAssertTrue(detects(field(id: "totp")))
    }

    func testStrongClueInClassCamelCase() {
        XCTAssertTrue(detects(field(classes: ["form-control", "jsVerificationCodeInput"])))
    }

    func testStrongClueInLabel() {
        XCTAssertTrue(detects(field(label: "Authentication code")))
    }

    func testStrongCluesTable() {
        for id in ["otp", "one-time-code", "oneTimeCode", "two_factor_token", "mfaCode", "2fa",
                   "security-code", "authenticator", "otp1"] {
            XCTAssertTrue(detects(field(id: id)), id)
        }
    }

    func testTurkishFolding() {
        for label in ["DOĞRULAMA KODU", "Tek Kullanımlık Şifre", "Güvenlik Kodu", "onay kodu"] {
            XCTAssertTrue(detects(field(label: label)), label)
        }
    }

    func testWeakNeedsPageClue() {
        XCTAssertFalse(detects(field(id: "code")))
    }

    func testWeakWithPageTitle() {
        XCTAssertTrue(detects(field(id: "code", title: "Two-factor authentication")))
    }

    func testWeakWithPagePath() {
        XCTAssertTrue(detects(field(label: "Kod", path: "/login/mfa")))
    }

    func testBoxesWithPageClue() {
        XCTAssertTrue(detects(field(label: "Digit 1", rowBoxes: 6, title: "Verify · 2FA")))
    }

    func testBoxesWithoutPageClue() {
        XCTAssertFalse(detects(field(label: "Digit 1", rowBoxes: 6)))
    }

    func testNegativesWin() {
        for id in ["promo_code", "sms_code", "zip", "cardNumber", "cvv"] {
            XCTAssertFalse(detects(field(id: id, title: "Two-factor authentication")), id)
        }
        XCTAssertFalse(detects(field(id: "otp", placeholder: "Search")))
        XCTAssertFalse(detects(field(label: "Email verification code")))
    }

    func testSearchSubrole() {
        XCTAssertFalse(detects(field(id: "otp", subrole: "AXSearchField")))
    }

    func testPasswordWithoutStrongClue() {
        XCTAssertFalse(detects(field(id: "password", subrole: "AXSecureTextField", title: "Two-factor authentication")))
        XCTAssertFalse(detects(field(id: "code", subrole: "AXSecureTextField", title: "Two-factor authentication")))
    }

    func testPasswordWithStrongClue() {
        XCTAssertTrue(detects(field(label: "One-time password", subrole: "AXSecureTextField")))
    }

    func testShortWordsInsideLongerWords() {
        for id in ["robotparts", "laptop", "barcode", "zipcode", "encode"] {
            XCTAssertFalse(detects(field(id: id, title: "Two-factor authentication")), id)
        }
    }

    func testNonTextRoles() {
        XCTAssertFalse(detects(field(id: "otp", role: "AXTextArea")))
        XCTAssertFalse(detects(field(id: "otp", role: "AXButton")))
    }

    func testEmptySnapshot() {
        XCTAssertFalse(detects(field()))
    }

    func testTokens() {
        XCTAssertEqual(OTPFieldDetector.tokens("OTPCode"), ["otp", "code"])
        XCTAssertEqual(OTPFieldDetector.tokens("jsVerificationCodeInput"), ["js", "verification", "code", "input"])
        XCTAssertEqual(OTPFieldDetector.tokens("one-time_code 2fa otp12"), ["one", "time", "code", "2fa", "otp"])
        XCTAssertEqual(OTPFieldDetector.tokens("Tek Kullanımlık ŞİFRE"), ["tek", "kullanimlik", "sifre"])
        XCTAssertEqual(OTPFieldDetector.tokens("123456"), ["123456"])
    }


    /// Turkish attaches endings to words; real labels almost never use the dictionary form.
    func testInflectedTurkishLabels() {
        XCTAssertTrue(detects(field(label: "Güvenlik kodunuz")))
        XCTAssertTrue(detects(field(label: "Onay kodunu gir")))
        XCTAssertTrue(detects(field(label: "GÜVENLİK KODUNUZU GİRİN")))
        XCTAssertTrue(detects(field(label: "Kodunuzu girin", title: "İki adımlı doğrulama")))
        XCTAssertFalse(detects(field(label: "Kodunuzu girin")), "a weak clue still needs the page to say 2FA")
        XCTAssertFalse(detects(field(label: "Kodlama dili", title: "Two-factor authentication")), "kodlama is not kodu")
    }

    func testCompoundIdentifiersWrittenAsOneWord() {
        for id in ["otpcode", "totpcode", "mfacode", "TOTPcode", "otp_input2", "mfatoken", "2facode"] {
            XCTAssertTrue(detects(field(id: id)), id)
        }
        for id in ["zipcode", "barcode", "robotcode", "decode"] {
            XCTAssertFalse(detects(field(id: id, title: "Two-factor authentication")), id)
        }
    }

    /// "The authenticator app on your phone" is the usual wording; only a code *sent* to the phone is not ours.
    func testAuthenticatorWordingOutweighsAMentionOfThePhone() {
        XCTAssertTrue(detects(field(label: "Enter the code from the authenticator app on your phone")))
        XCTAssertTrue(detects(field(label: "TOTP from your phone")))
        XCTAssertFalse(detects(field(label: "Enter the code we sent to your phone", title: "Two-factor authentication")))
        XCTAssertFalse(detects(field(id: "sms_otp")))
        XCTAssertFalse(detects(field(label: "Phone number", title: "Two-factor authentication")))
        XCTAssertFalse(detects(field(label: "Email for your authenticator backup")), "other vetoes still win")
    }

    /// A recovery, backup or country code is a code on a 2FA page, but not the one AuthBar has.
    func testOtherKindsOfCodeOnATwoFactorPage() {
        for id in ["recovery_code", "backup-code", "country_code", "recoveryCode"] {
            XCTAssertFalse(detects(field(id: id, title: "Two-factor authentication")), id)
        }
        XCTAssertTrue(detects(field(label: "Authentication code or backup code")), "a strong clue still wins")
    }

    /// The nine fields of Tests/Manual/otp-fields.html, with the facts Chrome reported for them
    /// through the Accessibility API (probed 2026-12-07). Guards the clue lists against drift.
    func testManualPageFieldsAsChromeReportsThem() {
        let title = "Two-factor authentication · AuthBar test page"
        func chrome(id: String, classes: [String] = [], placeholder: String? = nil, label: String? = nil,
                    subrole: String? = nil, boxes: Int = 0) -> FieldSnapshot {
            field(id: id, classes: classes, placeholder: placeholder, label: label, subrole: subrole, rowBoxes: boxes, title: title)
        }
        XCTAssertTrue(detects(chrome(id: "totp", classes: ["form-control", "js-verification-code-input"],
                                     placeholder: "XXXXXX", label: "Authentication code")))
        XCTAssertTrue(detects(chrome(id: "d1", label: "Digit 1 Digit 1", boxes: 6)))
        XCTAssertTrue(detects(chrome(id: "weak", label: "Code")))
        XCTAssertTrue(detects(chrome(id: "x9f3", label: "Doğrulama kodu Doğrulama kodu")))
        XCTAssertTrue(detects(chrome(id: "pwotp", label: "One-time password", subrole: "AXSecureTextField")))
        XCTAssertFalse(detects(chrome(id: "promo", placeholder: "Enter promo code", label: "Promo code")))
        XCTAssertFalse(detects(chrome(id: "q", placeholder: "Search", subrole: "AXSearchField")))
        XCTAssertFalse(detects(chrome(id: "pw", label: "Password", subrole: "AXSecureTextField")))
        XCTAssertFalse(detects(chrome(id: "sms", label: "Enter the code we sent to your phone")))
    }
}
