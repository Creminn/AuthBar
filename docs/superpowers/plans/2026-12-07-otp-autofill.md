# OTP Autofill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a 2FA code field gets focus in a browser or native app, AuthBar shows a suggestion next to it and types the current code on a click or on Control-Option-A.

**Architecture:** A background watcher polls the front app's focused element through the Accessibility API and turns it into a plain `FieldSnapshot`. Two pure functions decide what to do with it: `OTPFieldDetector` (is this a code field) and `AccountMatcher` (which accounts fit this site). A controller on the main thread wires those to a non-activating floating panel, a keystroke typer and a global hotkey.

**Tech Stack:** Swift 5 language mode, SwiftPM, AppKit + SwiftUI, ApplicationServices (AXUIElement), CoreGraphics (CGEvent), Carbon (RegisterEventHotKey), XCTest. No dependencies.

**Spec:** `docs/superpowers/specs/2026-12-04-otp-autofill-design.md`

## Global Constraints

- macOS 14+, one executable target, no dependencies, built by `build.sh`. Not sandboxed.
- All UI text is Turkish.
- Off by default. The checkbox label is `Otomatik doldur`. UserDefaults key `autofillEnabled`.
- A code is typed only after a click on a row or the shortcut. Detection alone never types.
- Shortcut is Control-Option-A, fixed. It types directly only when a suggestion is showing and its first row is `.remembered`; otherwise it opens the account list.
- Remembered picks: exact host (browsers) or bundle id (apps), in UserDefaults key `sitePicks`. Never in the Keychain. No change to the Keychain item or its format.
- Guessing uses equality only, on the registrable domain's main label. Never subdomain labels, never "contains". No guesses under the shared-hosting suffixes listed in the spec. No guesses for desktop apps.
- The watcher never reads `AXValue` of any field, never logs, never runs AX calls on the main thread, and uses a per-call messaging timeout of 0.25 s.
- Only these bundle ids are asked to expose page content (`AXEnhancedUserInterface`): `com.google.Chrome`, `company.thebrowser.Browser`, `com.brave.Browser`, `com.microsoft.edgemac`, `com.vivaldi.Vivaldi`, `com.operasoftware.Opera`, `org.chromium.Chromium`. The previous value is restored when the feature is switched off.
- At most 4 suggestion rows.
- New code under `Sources/AuthBar/Autofill/`.
- Few commits: one per task. Every commit passes a security-review gate. Do not push this branch.

## Review Focus

Inputs the spec implies but does not spell out. Each has a test in Task 1 unless marked manual.

1. Turkish casing and diacritics in labels (`DOĞRULAMA KODU`, `Tek Kullanımlık Şifre`): must be detected the same as the lowercase forms.
2. Short clue words inside longer words (`robotparts`, `laptop`, `barcode`, `zipcode`, `encode`): must not count as `otp` or `code`.
3. Odd hosts (IP address, `localhost`, trailing dot, upper case): no guess, no crash; remembered picks still work.
4. Accounts with an empty or punctuation-only issuer, and two accounts with the same issuer: no guess for the former, both listed for the latter.
5. Remembered picks that point at deleted accounts, or a `sitePicks` value of the wrong type in UserDefaults: ignored, no crash.
6. Manual: the user is still holding Control-Option when the code is typed; focus moves between click and typing.

---

### Task 1: Pure logic and its tests

**Files:**
- Create: `Sources/AuthBar/Autofill/FieldSnapshot.swift`
- Create: `Sources/AuthBar/Autofill/OTPFieldDetector.swift`
- Create: `Sources/AuthBar/Autofill/AccountMatcher.swift`
- Create: `Sources/AuthBar/Autofill/SitePicks.swift`
- Modify: `Package.swift` (add test target)
- Modify: `Sources/AuthBar/Store.swift` (own a `SitePicks`, forget on delete)
- Test: `Tests/AuthBarTests/OTPFieldDetectorTests.swift`, `AccountMatcherTests.swift`, `SitePicksTests.swift`

**Interfaces (produced):**

```swift
struct FieldSnapshot: Equatable {
    var role: String                 // "AXTextField", "AXComboBox", "AXTextArea", ...
    var subrole: String? = nil       // "AXSecureTextField", "AXSearchField"
    var domID: String? = nil
    var domClasses: [String] = []
    var placeholder: String? = nil
    var label: String? = nil         // title + description + title element text
    var help: String? = nil
    var frame: CGRect? = nil         // AX screen coordinates, origin top-left
    var rowBoxCount: Int = 0         // equal-sized text fields on the same row, this one included
    var host: String? = nil          // nil outside web content
    var pagePath: String? = nil
    var pageTitle: String? = nil     // web area title, else window title
    var bundleID: String
    var isSecure: Bool { subrole == "AXSecureTextField" }
}

enum OTPFieldDetector {
    static func isCodeField(_ f: FieldSnapshot) -> Bool
    static func tokens(_ text: String) -> [String]   // folded, camelCase split, trailing digits stripped
}

enum SiteKey: Hashable {
    case host(String)                // normalized: lowercased, no trailing dot
    case app(String)                 // bundle id
    init(snapshot: FieldSnapshot)    // host if present and non-empty, else app
    var storageKey: String           // host as is; apps as "app:<bundle id>"
    var displayName: String          // host, or bundle id's last component
}

struct Candidate: Equatable {
    enum Kind { case remembered, guess }
    let account: Account
    let kind: Kind
}

enum AccountMatcher {
    static func registrableDomain(of host: String) -> String?
    static func isSharedHosting(_ host: String) -> Bool
    static func candidates(for site: SiteKey, accounts: [Account], remembered: [UUID]) -> [Candidate]
}

final class SitePicks {
    init(defaults: UserDefaults = .standard)
    func accountIDs(for site: SiteKey) -> [UUID]          // most recent first
    func remember(_ id: UUID, for site: SiteKey)          // moves to front
    func forget(accountID: UUID)
}
```

`AccountStore` gains `let sitePicks: SitePicks` (init parameter with default) and calls `sitePicks.forget(accountID:)` in `delete` next to the favorites and order cleanup.

- [ ] **Step 1: Add the test target.** `Package.swift` gets `.testTarget(name: "AuthBarTests", dependencies: ["AuthBar"], swiftSettings: [.swiftLanguageMode(.v5)])`. Tests use `@testable import AuthBar`.

- [ ] **Step 2: Write the failing detector tests** (`OTPFieldDetectorTests`). A helper `field(id:classes:placeholder:label:subrole:role:rowBoxes:title:path:)` builds a snapshot with `bundleID: "com.google.Chrome"`, `role: "AXTextField"`.

| Test | Snapshot | Expected |
|---|---|---|
| `testStrongClueInID` | id `totp` | true |
| `testStrongClueInClassCamelCase` | classes `["form-control", "jsVerificationCodeInput"]` | true |
| `testStrongClueInLabel` | label `Authentication code` | true |
| `testStrongCluesTable` | each of ids `otp`, `one-time-code`, `oneTimeCode`, `two_factor_token`, `mfaCode`, `2fa`, `security-code`, `authenticator`, `otp1` | true |
| `testTurkishFolding` | labels `DOĞRULAMA KODU`, `Tek Kullanımlık Şifre`, `Güvenlik Kodu`, `onay kodu` | true |
| `testWeakNeedsPageClue` | id `code`, no page facts | false |
| `testWeakWithPageTitle` | id `code`, title `Two-factor authentication` | true |
| `testWeakWithPagePath` | label `Kod`, path `/login/mfa` | true |
| `testBoxesWithPageClue` | rowBoxes 6, label `Digit 1`, title `Verify · 2FA` | true |
| `testBoxesWithoutPageClue` | rowBoxes 6, label `Digit 1` | false |
| `testNegativesWin` | ids `promo_code`, `sms_code`, `zip`, `cardNumber`, `cvv`; placeholder `Search`; label `Email verification code` | false |
| `testSearchSubrole` | id `otp`, subrole `AXSearchField` | false |
| `testPasswordWithoutStrongClue` | subrole `AXSecureTextField`, id `password`, title `Two-factor authentication` | false |
| `testPasswordWithStrongClue` | subrole `AXSecureTextField`, label `One-time password` | true |
| `testShortWordsInsideLongerWords` | ids `robotparts`, `laptop`, `barcode`, `zipcode`, `encode`, with title `Two-factor authentication` | false |
| `testNonTextRoles` | role `AXTextArea`, id `otp`; role `AXButton`, id `otp` | false |
| `testEmptySnapshot` | no facts | false |

- [ ] **Step 3: Run `swift test --filter OTPFieldDetectorTests`.** Expected: compile failure, `OTPFieldDetector` not found.

- [ ] **Step 4: Implement `FieldSnapshot` and `OTPFieldDetector`.** Eligible roles: `AXTextField`, `AXComboBox`. `tokens`: fold with `.diacriticInsensitive` + `.caseInsensitive`, map `ı` to `i`; split on non-alphanumerics, at lower-to-upper boundaries and before the last capital of an acronym run (`OTPCode` gives `otp`, `code`); strip trailing digits from tokens longer than the digits. A term matches when its words appear as consecutive whole tokens. Term lists, already folded:
  - strong: `otp`, `totp`, `2fa`, `mfa`, `one time`, `onetime`, `two factor`, `twofactor`, `two step`, `twostep`, `verification code`, `verificationcode`, `auth code`, `authcode`, `authentication code`, `authenticator`, `security code`, `dogrulama kodu`, `dogrulama`, `tek kullanimlik`, `guvenlik kodu`, `onay kodu`
  - weak: `code`, `kod`, `kodu`, `token`, `pin`; or `rowBoxCount` in 4...8
  - negative: `search`, `email`, `phone`, `zip`, `postal`, `promo`, `coupon`, `captcha`, `card`, `cvv`, `cvc`, `sms`
  
  Own text is id, classes, placeholder, label, help. Order of checks: role; search subrole; negative in own text; strong in own text; secure fields stop here; weak in own text and strong in page title or path.

- [ ] **Step 5: Run the detector tests.** Expected: all pass.

- [ ] **Step 6: Write the failing matcher and picks tests.**

`AccountMatcherTests`, with accounts `GitHub`, `Google`, `Amazon Web Services`, `AWS`, a second `GitHub` (different name), one with issuer `""` and one with issuer `"--"`:

| Test | Input | Expected |
|---|---|---|
| `testRegistrableDomain` | `accounts.google.com`, `github.com`, `www.example.co.uk`, `a.b.example.com.tr`, `localhost`, `192.168.1.10`, `GitHub.com.` | `google.com`, `github.com`, `example.co.uk`, `example.com.tr`, nil, nil, `github.com` |
| `testGuessByIssuer` | host `github.com` | both GitHub accounts, kind `.guess`, in input order |
| `testGuessByFirstWord` | host `signin.aws.amazon.com` | `Amazon Web Services` only (not `AWS`) |
| `testNoGuessFromSubdomain` | host `github.evil.com` | empty |
| `testNoGuessFromContainment` | host `github-login.com` | empty |
| `testNoGuessOnSharedHosting` | hosts `evil.github.io`, `github.io`, `x.herokuapp.com` | empty; `isSharedHosting` true for all three |
| `testNoGuessForApps` | `.app("com.github.GitHubClient")` | empty |
| `testOddHosts` | `localhost`, `192.168.1.10`, `""` | empty, no crash |
| `testRememberedFirstThenGuesses` | host `github.com`, remembered `[second GitHub id]` | second GitHub `.remembered`, then first GitHub `.guess` |
| `testRememberedIgnoresMissingAccounts` | remembered contains an unknown UUID | skipped |
| `testRememberedIsExactHost` | remembered for `acme.okta.com`, query `other.okta.com` with no Okta account | empty |
| `testEmptyIssuerNeverGuessed` | host `example.com`, accounts with `""` and `"--"` issuers | empty |

`SitePicksTests`, each with a fresh `UserDefaults(suiteName:)` removed in `tearDown`:

| Test | Expected |
|---|---|
| `testRememberMovesToFront` | remember A then B then A gives `[A, B]` |
| `testHostsAreSeparate` | pick on `.host("a.example.com")` not returned for `.host("b.example.com")` |
| `testAppKeysDoNotCollideWithHosts` | `.app("github.com")` and `.host("github.com")` are separate |
| `testForgetRemovesEverywhere` | `forget(accountID:)` removes the id from every site; empty sites are dropped |
| `testMalformedDefaultsIgnored` | `sitePicks` set to a String, or to a dictionary with non-UUID strings, gives `[]` and later `remember` works |

- [ ] **Step 7: Run `swift test`.** Expected: compile failure for the new names.

- [ ] **Step 8: Implement `SiteKey`, `Candidate`, `AccountMatcher`, `SitePicks`, and the `AccountStore` hook.** Host normalization: lowercase, drop one trailing dot. `registrableDomain`: nil for fewer than two labels or an all-numeric last label; last three labels when the top level has two letters and the label before it is one of `co`, `com`, `org`, `net`, `gov`, `edu`, `ac`; else last two. Shared-hosting suffixes exactly as in the spec. Guess: main label equals the folded issuer with non-alphanumerics removed, or equals the issuer's first alphanumeric word; issuer must yield a non-empty value.

- [ ] **Step 9: Run `swift test` and `swift build`.** Expected: all tests pass, build succeeds.

- [ ] **Step 10: Commit** `Add code-field detection and account matching for autofill`, together with the spec and this plan.

---

### Task 2: System parts

**Files:**
- Create: `Sources/AuthBar/Autofill/FocusWatcher.swift`
- Create: `Sources/AuthBar/Autofill/CodeTyper.swift`
- Create: `Sources/AuthBar/Autofill/Hotkey.swift`
- Modify: `Sources/AuthBar/AuthBarApp.swift` (`--probe` flag in `AuthBarApp.init`)

**Interfaces:**
- Consumes: `FieldSnapshot`, `OTPFieldDetector.isCodeField`.
- Produces:

```swift
final class FocusWatcher {
    struct Focus {
        let snapshot: FieldSnapshot
        let element: AXUIElement
        let pid: pid_t
    }
    /// `onChange` runs on the main queue: a new focused text element, the same one with a
    /// new frame, or nil when focus is not on an eligible text element.
    init(onChange: @escaping (Focus?) -> Void)
    func start()
    func stop()                                   // also restores AXEnhancedUserInterface
    /// Front app right now, even when no text element is focused. Main queue.
    func frontApp(_ completion: @escaping ((pid: pid_t, bundleID: String)?) -> Void)
    /// True when `element` is still the focused element of `pid`. Main queue.
    func isFocused(_ element: AXUIElement, pid: pid_t, _ completion: @escaping (Bool) -> Void)
    static let chromiumBundleIDs: Set<String>
}

enum CodeTyper {
    /// Waits up to 1 s for Control/Option/Command/Shift to be released, then sends each digit
    /// as key down + key up. Runs off the main thread; `completion` on main.
    static func type(_ digits: String, completion: @escaping () -> Void)
}

final class Hotkey {
    init?(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void)   // nil if registration fails
    // deinit unregisters
}
```

- [ ] **Step 1: Implement `FocusWatcher`.** One serial queue; a `DispatchSourceTimer` every 0.4 s. Each tick: front app from `NSWorkspace` (skip own pid); for a Chromium bundle id, read and remember `AXEnhancedUserInterface` once per pid and set it true; read `AXFocusedUIElement`; if its role is not `AXTextField` or `AXComboBox` report nil once; if it equals the last element only re-read position and size and report when the frame moved; otherwise build the snapshot. Snapshot facts: `AXRole`, `AXSubrole`, `AXDOMIdentifier`, `AXDOMClassList`, `AXPlaceholderValue`, label from `AXTitle` + `AXDescription` + the `AXTitleUIElement`'s `AXValue` or `AXTitle`, `AXHelp`, `AXPosition`, `AXSize`. `rowBoxCount`: among the parent's children, and failing that the grandparent's descendants two levels down (examine at most 40 elements), count eligible text fields whose size matches within 2 pt, top edge within 2 pt, width at most 80 pt. Page facts: walk up at most 40 parents to `AXWebArea`, read `AXURL` and `AXTitle`; without one use the focused window's `AXTitle` and leave host nil. `AXValue` is never read.

- [ ] **Step 2: Implement `CodeTyper`.** `CGEventSource(stateID: .privateState)`, events posted to `.cghidEventTap` with `flags = []`, the ANSI digit key codes (0: 29, 1: 18, 2: 19, 3: 20, 4: 21, 5: 23, 6: 22, 7: 26, 8: 28, 9: 25) and `keyboardSetUnicodeString` set to the digit, 15 ms between keystrokes. Non-digit characters are skipped.

- [ ] **Step 3: Implement `Hotkey`** with `RegisterEventHotKey` and one process-wide `InstallEventHandler`; handlers looked up by hot key id; handler called on the main queue.

- [ ] **Step 4: Add the probe flag.** `AuthBar --probe [seconds]` (default 30) starts a `FocusWatcher`, prints one line per change with the snapshot's facts and the detector's verdict, then exits. It prints no account data. If `AXIsProcessTrusted()` is false it prints that and exits 1.

- [ ] **Step 5: Verify.** `swift build` succeeds; `swift test` still passes; `.build/debug/AuthBar --probe 3` exits cleanly (output depends on the screen state).

- [ ] **Step 6: Commit** `Add focus watcher, code typer and global hotkey`.

---

### Task 3: Panel, controller, app integration

**Files:**
- Create: `Sources/AuthBar/Autofill/SuggestionPanel.swift`
- Create: `Sources/AuthBar/Autofill/AutofillController.swift`
- Modify: `Sources/AuthBar/AuthBarApp.swift` (own the controller; footer checkbox and permission note)
- Create: `Tests/Manual/otp-fields.html` (hand-check page from the spec's Testing section)
- Modify: `README.md` (feature, permission, shortcut, probe flag)

**Interfaces:**
- Consumes: everything from Tasks 1 and 2, `AccountStore`, `TOTP`.
- Produces:

```swift
final class AutofillController: ObservableObject {
    @Published private(set) var needsPermission: Bool
    var isEnabled: Bool { get set }               // persists `autofillEnabled`, starts/stops
    init(store: AccountStore)
    func openAccessibilitySettings()
    static func ranked(for site: SiteKey, store: AccountStore) -> [Candidate]   // matcher + picks
}

final class SuggestionPanel {
    struct Row: Identifiable { let id: UUID; let account: Account; let kind: Candidate.Kind? }  // nil kind: plain list row
    init()
    var isShowingSuggestion: Bool { get }
    func showSuggestion(rows: [Row], siteName: String, near frame: CGRect?,
                        onPick: @escaping (Account) -> Void,
                        onChoose: @escaping () -> Void,      // "Hesap seç" row
                        onClose: @escaping () -> Void)
    func showPicker(rows: [Row], siteName: String, near frame: CGRect?,
                    onPick: @escaping (Account) -> Void, onCancel: @escaping () -> Void)
    func hide()
}
```

- [ ] **Step 1: Implement `SuggestionPanel`.** An `NSPanel` subclass, style `[.borderless, .nonactivatingPanel]`, level `.statusBar`, `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary]`, `hidesOnDeactivate = false`, `canBecomeKey` true only in picker mode. SwiftUI content, 300 pt wide. Suggestion row: shield icon, title, subtitle, live formatted code, countdown ring (same look as the menu row), second line with the site name, `ilk kullanım` in orange for `.guess`, the shortcut hint `⌃⌥A` on the first row when it is `.remembered`, and a close button. Empty rows show one row `Hesap seç`. Picker: search field with focus, list capped at 6 visible rows, Up/Down move the selection, Return picks, Escape cancels, click picks. Placement: convert the AX frame to Cocoa coordinates with the primary screen's height; 6 pt below the field, above it when it would leave the screen's visible frame; clamp horizontally; at the mouse when the frame is nil.

- [ ] **Step 2: Implement `AutofillController`.**
  - On enable: `AXIsProcessTrustedWithOptions` with the prompt option; trusted starts the watcher and registers the hotkey; untrusted sets `needsPermission`. A 2 s timer re-checks trust while enabled and starts or stops accordingly.
  - On focus: hide unless the snapshot is a code field, the store has accounts and no `loadError`, the element was not closed by the user, and the quiet period (5 s per pid after a fill) is over. Rows are `ranked(...)`'s first 4.
  - Row click: check `isFocused`, type the code computed at that moment, `remember`, hide, start the quiet period.
  - `Hesap seç` click and the picker: list is remembered, then guesses, then all other accounts with favorites first. After a pick: hide, wait 120 ms for focus to return, then for a detected field check `isFocused` before typing; for an undetected one type without the check.
  - Hotkey: suggestion showing with a `.remembered` first row types that row; anything else opens the picker at the current focus's frame or at the mouse, with the site key taken from the current focus or, failing that, from `frontApp`.
  - On disable: stop the watcher, drop the hotkey, hide the panel.

- [ ] **Step 3: Wire into the app.** `AppDelegate` creates `AutofillController(store:)` after the store and injects it as an environment object. Footer gets a second row: the `Otomatik doldur` toggle with a `⌃⌥A` hint. While `needsPermission`: a caption `Otomatik doldurma için Erişilebilirlik izni gerekli.` and a button `Ayarları aç` that opens `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`.

- [ ] **Step 4: Add `Tests/Manual/otp-fields.html` and the README section** (`## Otomatik doldurma`): what it does, how to switch it on, the permission and the signature note, the shortcut, what is read and what is not, `--probe`.

- [ ] **Step 5: Verify.** `swift build` and `swift test` pass; `./build.sh` produces `build/AuthBar.app`.

- [ ] **Step 6: Commit** `Add autofill suggestions for 2FA code fields`.

---

### Task 4: Probe and by-hand checks (needs the Mac unlocked)

Blocked while the screen is locked: macOS hides other apps' elements from the Accessibility API.

- [ ] **Step 1: Probe.** Open `Tests/Manual/otp-fields.html?cycle=1` in Chrome, Arc and Safari and run `.build/debug/AuthBar --probe 25` for each. Record which facts each browser exposes and whether the verdicts match the page's labels (fields 1, 2, 4, 9 offered with the page title's clue; 5, 6, 7, 8 not). If Chrome exposes no page fields, stop and report: the spec's fallback applies.
- [ ] **Step 2: Tune** the clue lists or the snapshot from what the probe shows; keep the unit tests in step.
- [ ] **Step 3: By-hand checklist** in the real app, after the user grants Accessibility:
  - suggestion appears under field 1 and does not take focus from it
  - click types six digits; six-box input fills across boxes; nothing re-appears for 5 s
  - nothing is typed without a click or the shortcut
  - first use on a host needs a pick; second use offers the account with `⌃⌥A`
  - shortcut with Control-Option still held types clean digits
  - close button keeps it closed while the field has focus
  - switching the checkbox off removes the panel, the hotkey and the browser switch
  - deleting an account removes it from suggestions
- [ ] **Step 4: Commit** any tuning as `Tune autofill detection from real pages`.
