import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// Wires the focus watcher, detector, matcher, panel, typer and shortcut together.
/// A code is typed only from `fill`, which is reached only by a click on a row or the shortcut.
final class AutofillController: ObservableObject {
    private static let enabledKey = "autofillEnabled"
    private static let maxRows = 4
    /// After a fill, how long the same app gets no new suggestion (six-box inputs move focus while filling).
    private static let quietPeriod: TimeInterval = 5
    /// Time for keyboard focus to return to the field after the account list closes.
    private static let focusReturnDelay: TimeInterval = 0.12
    private static let focusRetryDelay: TimeInterval = 0.08
    private static let unknownSiteName = "Site belirlenemedi"

    /// True while the feature is switched on but macOS has not granted Accessibility access.
    @Published private(set) var needsPermission = false
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            refresh(prompt: isEnabled)
        }
    }

    private let store: AccountStore
    private let panel = SuggestionPanel()
    private lazy var watcher = FocusWatcher { [weak self] in self?.focusChanged($0) }
    private var hotkey: Hotkey?
    private var trustTimer: Timer?
    private var running = false

    /// The focused text field, detected as a code field or not.
    private var focus: FocusWatcher.Focus?
    /// The suggestion on screen. `candidates` are accounts already used on `site`. `site` is
    /// nil when the field cannot be tied to one; then there are no candidates, nothing is
    /// remembered and the shortcut never types directly.
    private var shown: (focus: FocusWatcher.Focus, site: SiteKey?, candidates: [Candidate])?
    /// The app in which the user closed a suggestion. It stays closed while focus stays on
    /// code fields there: the boxes of a six-box input are separate fields.
    private var closedIn: pid_t?
    private var quietUntil: [pid_t: Date] = [:]

    init(store: AccountStore) {
        self.store = store
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        refresh(prompt: false)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Accounts for `site`, as the account list orders them: used here before, then guesses.
    /// Favorites lead within each group. None for an unknown site.
    static func ranked(for site: SiteKey?, store: AccountStore) -> [Candidate] {
        guard let site else { return [] }
        return AccountMatcher.candidates(for: site, accounts: store.accounts(favorite: true) + store.accounts(favorite: false),
                                         remembered: store.sitePicks.accountIDs(for: site))
    }

    /// What a suggestion may name on its own: only accounts already used on this exact site.
    /// A name match is never offered unasked, because a look-alike address can carry the same
    /// name. Guesses only order the account list, which the user opens.
    static func suggested(for site: SiteKey?, store: AccountStore) -> [Candidate] {
        Array(ranked(for: site, store: store).filter { $0.kind == .remembered }.prefix(maxRows))
    }

    static func staysClosed(closedIn: pid_t?, focusPid: pid_t?, isCodeField: Bool) -> Bool {
        guard let closedIn, let focusPid else { return false }
        return closedIn == focusPid && isCodeField
    }

    /// After the account list closes: is keyboard focus back in the app, and on the site, the
    /// list was opened for? Another app may have come forward, or the page may have changed.
    static func isSameTarget(now: (site: SiteKey?, pid: pid_t)?, site: SiteKey?, pid: pid_t?) -> Bool {
        guard let now, let pid else { return false }
        return now.pid == pid && now.site == site
    }

    // MARK: On and off

    /// Follows the checkbox and the permission; `prompt` shows the system's permission dialog.
    private func refresh(prompt: Bool) {
        guard isEnabled else {
            trustTimer?.invalidate()
            trustTimer = nil
            needsPermission = false
            return stop()
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        if needsPermission == trusted { needsPermission = !trusted }
        trusted ? start() : stop()
        // The permission can be granted or withdrawn in System Settings at any time.
        if trustTimer == nil {
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh(prompt: false) }
        }
    }

    private func start() {
        guard !running else { return }
        running = true
        watcher.start()
        hotkey = Hotkey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.shortcutPressed()
        }
    }

    /// `wait` is for quitting: the browsers get their switch back before the process ends.
    private func stop(wait: Bool = false) {
        guard running else { return }
        running = false
        watcher.stop(wait: wait)
        hotkey = nil
        panel.hide()
        focus = nil
        shown = nil
        closedIn = nil
    }

    /// Call when AuthBar quits.
    func shutdown() {
        trustTimer?.invalidate()
        trustTimer = nil
        stop(wait: true)
    }

    // MARK: Suggesting

    private var hasUsableAccounts: Bool { store.loadError == nil && !store.accounts.isEmpty }

    private func focusChanged(_ new: FocusWatcher.Focus?) {
        guard running else { return }
        focus = new
        let onCodeField = new.map { OTPFieldDetector.isCodeField($0.snapshot) } ?? false
        if !Self.staysClosed(closedIn: closedIn, focusPid: new?.pid, isCodeField: onCodeField) { closedIn = nil }
        // While the account list is open, AuthBar itself has keyboard focus.
        guard !panel.isShowingPicker else { return }
        guard let new, shouldSuggest(for: new) else { return hideSuggestion() }

        if let shown, CFEqual(shown.focus.element, new.element) {
            // The field moved. The panel follows it and ignores clicks again for a moment.
            self.shown = (new, shown.site, shown.candidates)
            return panel.move(near: new.snapshot.frame)
        }
        let site = SiteKey(snapshot: new.snapshot)
        let candidates = Self.suggested(for: site, store: store)
        shown = (new, site, candidates)
        panel.showSuggestion(
            rows: candidates.map { .init(account: $0.account, kind: $0.kind) },
            siteName: name(of: site, pid: new.pid), near: new.snapshot.frame,
            onPick: { [weak self] account in self?.fill(account, into: new, site: site) },
            onChoose: { [weak self] in self?.openPicker(for: new, site: site, pid: new.pid) },
            onClose: { [weak self] in
                self?.closedIn = new.pid
                self?.hideSuggestion()
            })
    }

    private func shouldSuggest(for focus: FocusWatcher.Focus) -> Bool {
        guard hasUsableAccounts, OTPFieldDetector.isCodeField(focus.snapshot) else { return false }
        if closedIn == focus.pid { return false }
        return (quietUntil[focus.pid] ?? .distantPast) < Date()
    }

    private func hideSuggestion() {
        shown = nil
        if panel.isShowingSuggestion { panel.hide() }
    }

    private func name(of site: SiteKey?, pid: pid_t) -> String {
        guard let site else { return Self.unknownSiteName }
        if case .app = site, let name = NSRunningApplication(processIdentifier: pid)?.localizedName { return name }
        return site.displayName
    }

    // MARK: Filling

    /// Types `account`'s current code, once keyboard focus is where the user chose it for:
    /// the very same field when one was detected (`field`), otherwise the same app and site.
    /// Checked a few times, because focus takes a moment to return after the account list
    /// closes, and once more just before the keys go out. If focus is elsewhere, nothing is
    /// typed, nothing is remembered and AuthBar beeps.
    private func fill(_ account: Account, into field: FocusWatcher.Focus?, site: SiteKey?, pid: pid_t? = nil,
                      attemptsLeft: Int = 4) {
        hideSuggestion()
        let pid = field?.pid ?? pid
        if let pid { quietUntil[pid] = Date().addingTimeInterval(Self.quietPeriod) }
        let watcher = watcher
        let proceed = { [weak self] (onTarget: Bool) in
            guard let self, self.running else { return }
            guard onTarget else {
                guard attemptsLeft > 0 else { return NSSound.beep() }
                return DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusRetryDelay) { [weak self] in
                    self?.fill(account, into: field, site: site, pid: pid, attemptsLeft: attemptsLeft - 1)
                }
            }
            let stillOnTarget: () -> Bool = {
                if let field { return watcher.isFocusedNow(field.element, pid: field.pid) }
                return Self.isSameTarget(now: watcher.currentSiteNow(), site: site, pid: pid)
            }
            CodeTyper.type(TOTP.code(for: account), confirm: stillOnTarget, completion: { [weak self] typed in
                guard typed else { return NSSound.beep() }
                if let site { self?.store.sitePicks.remember(account.id, for: site) }
            })
        }
        if let field {
            watcher.isFocused(field.element, pid: field.pid, proceed)
        } else {
            watcher.currentSite { proceed(Self.isSameTarget(now: $0, site: site, pid: pid)) }
        }
    }

    /// The account list: accounts linked to the site first, then all others, favorites leading.
    private func openPicker(for field: FocusWatcher.Focus?, site: SiteKey?, pid: pid_t) {
        guard hasUsableAccounts else { return NSSound.beep() }
        hideSuggestion()
        let ranked = Self.ranked(for: site, store: store)
        let listed = Set(ranked.map(\.account.id))
        let others = (store.accounts(favorite: true) + store.accounts(favorite: false)).filter { !listed.contains($0.id) }
        // A detected field must itself have focus again before typing; for anything else the
        // app and the site must still be the ones the list was opened for.
        let checked = field.flatMap { OTPFieldDetector.isCodeField($0.snapshot) ? $0 : nil }
        panel.showPicker(
            rows: ranked.map { .init(account: $0.account, kind: $0.kind) } + others.map { .init(account: $0, kind: nil) },
            siteName: name(of: site, pid: pid), near: field?.snapshot.frame,
            onPick: { [weak self] account in
                self?.panel.hide()
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusReturnDelay) {
                    self?.fill(account, into: checked, site: site, pid: pid)
                }
            },
            onForget: { [weak self] account in
                guard let self, let site else { return }
                self.store.sitePicks.forget(account.id, for: site)
                self.openPicker(for: field, site: site, pid: pid)
            },
            onCancel: { [weak self] in self?.panel.hide() })
    }

    /// Types directly only when a suggestion is showing whose first account was already used
    /// on this site. Everything else opens the account list, where the user picks explicitly.
    private func shortcutPressed() {
        guard running else { return }
        if panel.isShowingPicker { return panel.hide() }
        if let shown {
            if let first = shown.candidates.first, first.kind == .remembered {
                fill(first.account, into: shown.focus, site: shown.site)
            } else {
                openPicker(for: shown.focus, site: shown.site, pid: shown.focus.pid)
            }
        } else if let focus {
            openPicker(for: focus, site: SiteKey(snapshot: focus.snapshot), pid: focus.pid)
        } else {
            watcher.currentSite { [weak self] current in
                guard let current, current.pid != getpid() else { return }
                self?.openPicker(for: nil, site: current.site, pid: current.pid)
            }
        }
    }
}
