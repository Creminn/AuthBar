# Autofill for 2FA code fields — design

Date: 2026-12-04
Status: approved 2026-12-07; amended during implementation (see "Changes made while building")

## Intent

Today, using a code means: notice the site wants one, open AuthBar's menu, find the
account, click to copy, switch back, paste. The request is for AuthBar to notice a 2FA
code field when it shows up on screen and offer the right code right there, so filling
it is one action.

Assumed, not confirmed: codes are mostly typed in Chrome (the default browser on this
Mac), sometimes in Arc or Safari, occasionally in a desktop app.

## Goals

- When a 2FA code field gets keyboard focus in Chrome, Arc or Safari, a small AuthBar
  suggestion appears next to the field within about half a second.
- The suggestion shows the account it will use, the live code, and the site it thinks
  it is on. One click, or one keyboard shortcut, types the current code into the field.
- When AuthBar cannot tell which account belongs to the site, it lets the user pick
  once and remembers the pick for that site.
- A keyboard shortcut summons the suggestion on whatever is focused, for fields the
  detection missed and for places with no detectable field (a terminal prompt).
- Desktop apps get a suggestion only when they already expose their fields to macOS
  without being asked (native AppKit and SwiftUI apps). Electron apps and terminals do
  not, and are served by the shortcut alone.
- Everything stays local. No network, no clipboard use, secrets stay in the Keychain
  in their current format.

## Non-goals

- Submitting the form. AuthBar types the digits and stops.
- Codes sent by SMS or email. AuthBar only knows authenticator codes.
- HOTP accounts (already unsupported).
- A browser extension, or integration with macOS's own AutoFill.
- A settings screen for changing the shortcut. Fixed in this version.
- Firefox. It may work, but it is not tested or tuned for.

## Anti-goals

These would make the feature a failure even if it works:

- **Typing a code nobody asked for.** A code is typed only after a click on the
  suggestion or the shortcut. Detection alone never types. A wrong guess must cost
  nothing more than a suggestion the user ignores.
- **Offering a code to a look-alike site.** Where this conflicts with convenience,
  this wins. None of `github.evil.com`, `github-login.com` or `evil.github.io` may be
  matched to "GitHub", and a pick made on one host is never reused on another. The
  first fill on any host is a deliberate choice made with the host in view; only after
  that can the shortcut fill directly. The suggestion always shows the host.
- **Watching more than needed.** AuthBar reads the focused field's descriptive facts
  (kind, id, class, placeholder, label), the page's address and title. It does not read
  what the user types, does not log, and stores nothing except site → account picks.
- **Slowing the menu bar.** Questions to other apps never run on the main thread and
  always have a short timeout, so a hung app cannot freeze AuthBar.
- **Putting saved accounts at risk.** No change to the Keychain item or its format.

## Constraints

- Swift package, one executable target, macOS 14+, no dependencies, built by
  `build.sh` into an `LSUIElement` app. Not sandboxed. Keep all of that.
- UI text is Turkish, matching the rest of the app.
- Needs the macOS Accessibility permission. Permission is tied to the app's signature:
  it sticks across rebuilds with a Developer ID signature (how the installed copy is
  signed) and is asked again after every ad-hoc rebuild. The README already explains
  this for the Keychain; the same note applies here.
- The repo is public and others build it, so the feature is off until switched on.
  Nobody gets a system permission prompt just for launching AuthBar.
- Accounts store only issuer, name and secret. There is no website to match against.

## Approaches

**A. Watch the focused field through the Accessibility API. Chosen.**
AuthBar asks macOS which field has focus in the front app and what is known about it.
Works in Chrome, Arc, Safari and desktop apps with one permission, stays all Swift
inside the one app. Trade-off: detection is by clues, not certainty, so it will
sometimes miss a field or suggest where it should not. The shortcut covers misses, and
the never-type-unasked rule makes wrong suggestions harmless. Chromium browsers only
expose page content to other apps once asked to, which has a cost (see Risks).

**B. Browser extension plus a bridge to AuthBar.**
The extension sees the page itself, so detection is more exact (sites often mark code
fields with `autocomplete="one-time-code"`) and the suggestion could be drawn inside
the page. Trade-offs: browsers only; a second codebase in JavaScript; installed per
browser in developer mode or published to a store; Safari needs a separate Xcode-built
extension; codes leave AuthBar's process for the browser's. Too much machinery for a
small local app. Remains the fallback if A turns out not to work in Chrome.

**C. macOS's own AutoFill (credential provider extension).**
The most native result in Safari and desktop apps. Trade-offs: no evidence it reaches
Chrome or Arc, which is where codes are mostly typed; needs an Xcode project with an
extension target, a provisioning profile and a shared Keychain group, which replaces
the current one-file build. Rejected.

**D. Shortcut only, no detection.**
Simple and reliable, but it is not "appears when the field appears". Kept as part of A.

The user described the outcome and left the mechanism open, so A is the builder's
pick rather than something the user chose between alternatives.

## Design

### What the user sees

Suggestion, placed just under the focused field (above it when there is no room):

```
  Enter the 6-digit code
  [ |                    ]              <- the site's field

  +--------------------------------------------+
  | (shield) GitHub                 482 913 (17)|   <- AuthBar
  |          user@...    github.com   ^⌥A  [x] |
  +--------------------------------------------+
```

- One matching account: the row above. Click anywhere on it, or press the shortcut, to
  type the code.
- Several matching accounts: one row each, at most four, best match first. The
  shortcut fills the first.
- No matching account: a single row "Hesap seç" that opens a searchable list of all
  accounts, favorites first. Picking one types its code and remembers it for the site.
- A guessed match that has never been used on this host is marked as a guess (wording
  left to the builder) and is remembered for the host once the user clicks it.
- The suggestion never takes keyboard focus from the field. The account list does
  while it is open, so its search box and arrow keys work, and it hands focus back to
  the field before anything is typed.
- The suggestion disappears when focus leaves the field, the front app changes, after
  a fill, or on the close button. Closed stays closed while that field keeps focus.
  After a fill it does not reappear in that window for a few seconds, so six-box
  inputs do not re-trigger it.
- Colors, type and the countdown ring follow the existing account row.

Switching it on: a checkbox "Otomatik doldur" in the popover footer, off by default.
Turning it on without permission shows the system prompt. While permission is missing
the popover shows a short note with a button that opens the Accessibility pane in
System Settings. AuthBar notices when permission is granted or taken away without a
restart.

Shortcut: Control-Option-A, fixed. It types directly in exactly one case: a suggestion
is showing and its first row is an account already used on this host. In every other
case it opens the account list with keyboard focus (accounts used on this host or app
first, then guesses, then the rest), where Enter or a click picks one. The list opens
at the focused field, or at the mouse pointer when the field's position is unknown.
So the first fill on a host is always an explicit pick, by click or from the list.

### Parts

All new code goes under `Sources/AuthBar/Autofill/`. `AppDelegate` owns one controller
and starts or stops it with the checkbox and the permission state.

1. **Focus watcher.** Follows the front app and reports each change of focused element
   as a snapshot: kind of element, id, class list, placeholder, label, position and
   size, neighbouring fields on the same row, plus the page host, page title and app
   bundle id. Ignores AuthBar's own windows. Runs off the main thread with a short
   per-call timeout. For a fixed list of Chromium browsers (Chrome, Arc, Brave, Edge,
   Vivaldi, Opera, Chromium) it asks the app to expose its page content, and withdraws
   that request when the feature is switched off. No other app is asked: Electron
   apps are left alone, because some of them (VS Code-based editors) switch into a
   screen-reader mode when asked.
2. **Detector.** A pure function from a snapshot to "code field or not". No system
   calls, so it is unit-tested with a table of cases.
3. **Matcher.** A pure function from site and accounts to a ranked list. Also unit-tested.
4. **Suggestion panel.** The floating, non-activating panel described above.
5. **Typer.** Sends the digits as keystrokes to whatever has focus. Uses the code that
   is current at the moment of the fill, not the one shown when the panel appeared.
6. **Shortcut.** A system-wide hotkey that needs no permission of its own.
7. **Controller.** Wires the parts together and holds the on/off and suppression state.

### Detection rules

A field is offered a suggestion when either holds:

- **Strong clue in the field itself.** Its id, class, placeholder or label contains
  one of: `otp`, `totp`, `2fa`, `mfa`, `one-time`, `onetime`, `two-factor`,
  `twofactor`, `two-step`, `verification code`, `verificationcode`, `auth code`,
  `authcode`, `authentication code`, `authenticator`, `security code`,
  `doğrulama kodu`, `dogrulama`, `tek kullanımlık`, `güvenlik kodu`, `onay kodu`.
- **Weak clue in the field plus a clue on the page.** Weak: the word `code`, `kod`,
  `token` or `pin`, or a row of four to eight equal one-character boxes. Page clue: a
  strong word in the page title or the address path.

A field is never offered one when its own facts say it is something else: a password
field without a strong clue, or any of `search`, `email`, `phone`, `zip`, `postal`,
`promo`, `coupon`, `captcha`, `card`, `cvv`, `cvc`, `sms`.

The lists live in one place and are meant to be tuned from what real sites expose.

### Matching rules

Candidates for a field, in order:

1. **Remembered.** Accounts the user has already used on this exact host
   (`accounts.google.com`, not `google.com`), or in this app by bundle id, most recent
   first. Exact host means a pick on `acme.okta.com` is never offered on
   `other.okta.com`.
2. **Guess.** The main label of the page's registrable domain equals the issuer with
   spaces and punctuation removed, lowercased, or equals the issuer's first word
   (`GitHub` and `github.com`; `Amazon Web Services` and `amazon.com`). Equality only,
   never "contains", so `github-login.com` does not match. Subdomain labels are never
   used. Desktop apps get no guesses.
3. **Nothing.** The "Hesap seç" row.

Registrable domain, used for guessing only, is approximated without a public-suffix
list: the last two labels, or the last three when the second-to-last is one of `co`,
`com`, `org`, `net`, `gov`, `edu`, `ac` under a two-letter top level
(`example.com.tr`, `example.co.uk`). No guess is made at all for hosts under a
built-in list of shared-hosting suffixes, where anyone can get a name: `github.io`,
`gitlab.io`, `herokuapp.com`, `vercel.app`, `netlify.app`, `pages.dev`, `workers.dev`,
`web.app`, `firebaseapp.com`, `appspot.com`, `azurewebsites.net`, `cloudfront.net`,
`amazonaws.com`, `blogspot.com`, `ngrok.io`, `ngrok-free.app`. The list is a code
constant, so nothing new has to be packaged by `build.sh`.

Remembered picks are stored in UserDefaults as exact host or bundle id -> account
ids, alongside the existing favorites and order, so learning a site never rewrites
the Keychain item. Deleting an account removes it from the remembered picks.

## Risks

- **Chromium exposure.** Chrome and Arc build the information other apps can read
  only after being asked (documented as the `AXEnhancedUserInterface` switch; Electron
  uses `AXManualAccessibility`). Having it on costs the browser some CPU and memory
  and is known to make third-party window-snapping tools animate badly. It is also
  unconfirmed which field facts current Chrome exposes (id and class are expected).
  **The first build step is therefore a throwaway probe**: a script that, on real 2FA
  pages in Chrome, Arc and Safari, prints what is readable from the focused field with
  and without the switch, and whether focus changes inside a page are announced or
  need polling. Its findings settle the watcher's method and tune the clue lists.
  If Chrome cannot be read usefully, stop and come back: the answer is then the
  shortcut alone in Chrome, or approach B.
- **False suggestions on SMS and email code pages.** They look the same as
  authenticator pages. Accepted: the suggestion is ignorable and nothing is typed.
- **Keystrokes into the wrong place.** If focus moves between click and typing, the
  digits go elsewhere. The typer checks that the focused element is still the one the
  suggestion was for and does nothing otherwise. A pick from the account list opened
  on an undetected field has no such element to check, so it types into whatever has
  focus once the list closes. That is the point of that path.

## Changes made while building

Found by the security reviews during implementation, all tightening the anti-goals:

- **A page with no provable site gets no site key.** A field inside web content whose page
  has no host (`about:srcdoc`, `data:`, local files) is never treated as "the browser".
  Neither is a field whose surroundings could not be read all the way up to the application
  (nested too deep, or a read failed), nor anything else in a known browser (its address
  bar, a window whose focus cannot be read). For such a field AuthBar offers only the
  account list, remembers nothing and never types from the shortcut directly. Before this,
  a page could hide its address and inherit accounts remembered for the browser.
- **A guess is never offered unasked.** The suggestion names an account only on a host
  where that account has been used before. An account whose name merely matches the site
  (a guess) appears only in the account list, first and marked "ilk kullanım", after the
  user opens the list. The matching rules above allowed a guess row in the suggestion;
  that row would also have appeared on a look-alike address under another ending
  (`github.ws`), which the anti-goal forbids. The cost is one extra step the first time an
  account is used on a site.
- **Clicks are ignored for half a second after the panel appears, changes or moves,** so a
  page cannot time a focus change, or move its field, to put the suggestion under a click
  already on its way, and the second half of a double-click cannot pick from the account
  list the first half opened. Return in the account list and the shortcut are not delayed.
- **After the account list, the code is typed only where the list was opened.** For a
  detected field that is the same field; for anything else, the same app and the same
  site. If focus went elsewhere, nothing is typed and AuthBar beeps.
- **Only an https page is a site, and a port is part of it.** A plain http page can be
  anyone on the network answering under the real name, and another port on the same
  machine can be another program. Such pages get the account list only.
- **Any app registered to open web links counts as a browser,** on the built-in list or
  not, so no browser can end up with a key shared by all its pages. The price: in apps
  that also open links (a terminal with a built-in browser), picks are not remembered.
- **In the account list, nothing is selected unless the top account was already used on
  this site.** Return then does nothing until the user moves the selection or searches.
- **Focus is checked once more just before the keys go out,** after the wait for the
  shortcut's own keys to come up, and the app must be the one in front. A pick is
  remembered only after its code was actually typed.
- **`--probe` exists only in debug builds.** In the installed app any program could have
  started AuthBar with that flag and read, through AuthBar's Accessibility permission,
  which pages the user is on.
- **Site names are cut at the front when they do not fit,** so the end of a long address,
  which says whose it is, stays visible.
- **A suggestion that names accounts also offers "Başka hesap…",** which opens the account
  list, and the list can forget ("Unut") the link between this site and an account. Without
  these, a second account on the same site was out of reach once one had been used there.
- **The request to browsers is handed back on quit as well,** and AuthBar remembers which
  browsers it switched on, so a browser is still handed back after AuthBar was killed. A
  request that fails (a browser still starting up) is repeated.
- **Closing a suggestion holds across the boxes of a six-box input,** until focus leaves
  the code fields of that app.
- **Clue lists tuned** from what real pages say: Turkish endings on "kodu" (`kodunuzu`),
  identifiers written as one word (`otpcode`, `TOTPcode`), "the authenticator app on your
  phone" (only a code *sent* to the phone is refused), and recovery, backup and country
  codes on 2FA pages.
- **The app is signed with the hardened runtime** (`build.sh`), so other programs cannot
  load their own code into AuthBar and borrow its Keychain and Accessibility access. The
  camera gets an explicit entitlement because the hardened runtime requires one.
- The suggestion panel is excluded from screenshots and screen sharing where macOS
  honors that request.

## Decided by the builder, not the user

Open to change on review:

- Approach A, as explained above.
- Off by default, switched on with a checkbox.
- The shortcut is Control-Option-A and is not configurable.
- Only Chromium browsers are asked to expose page content. Electron apps and
  terminals are shortcut-only.
- The look-alike rules: exact-host memory, equality-only guessing, the shared-hosting
  list, and no direct shortcut fill before a host has been used once.
- Remembered picks live in UserDefaults, not the Keychain.
- Work goes on a new branch from the current head of `feat/camera-scan-and-favorites`,
  because it builds on favorites and ordering that are not on `main` yet.

## Testing

- Unit tests for the detector and the matcher, as tables of cases. This adds the
  package's first test target.
- A local HTML page with the shapes that matter (single code field, six boxes, promo
  code, search box, password, SMS code) for checking by hand in each browser.
- A by-hand checklist against real sign-ins before calling it done, including: the
  suggestion does not steal focus, nothing is typed without a click or the shortcut,
  switching the feature off removes every trace of it.

## Left to the builder

- How the watcher learns about focus changes (notifications, polling, or both),
  decided by the probe.
- Exact wording of Turkish strings, panel dimensions and footer layout.
- How long the post-fill quiet period is, and how the panel behaves on full-screen
  spaces and multiple displays.
- File-by-file split inside `Sources/AuthBar/Autofill/`.
- README section describing the feature and the permission.
