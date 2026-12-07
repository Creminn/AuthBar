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
}
