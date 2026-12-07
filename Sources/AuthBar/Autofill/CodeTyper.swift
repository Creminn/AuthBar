import CoreGraphics
import Foundation

/// Types a code into whatever has keyboard focus, as ordinary key presses. Does not use the clipboard.
enum CodeTyper {
    /// ANSI key codes for the digit row, indexed by digit.
    private static let digitKeyCodes: [UInt16] = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]
    private static let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    static func keyCode(for digit: Character) -> UInt16? {
        guard digit.isASCII, let value = digit.wholeNumberValue, digitKeyCodes.indices.contains(value) else { return nil }
        return digitKeyCodes[value]
    }

    /// Characters that are not ASCII digits are skipped. `confirm` is asked once, off the main
    /// queue, at the last moment: after the wait for the shortcut's keys to come up and before
    /// the first key goes out. False sends nothing. `completion` runs on the main queue and
    /// says whether the code was typed. Tests replace `post`.
    static func type(_ digits: String, confirm: @escaping () -> Bool = { true },
                     post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) },
                     completion: @escaping (Bool) -> Void = { _ in }) {
        DispatchQueue.global(qos: .userInitiated).async {
            waitForModifierRelease()
            guard confirm() else { return DispatchQueue.main.async { completion(false) } }
            // A private source keeps the keys the user is physically holding out of these events.
            let source = CGEventSource(stateID: .privateState)
            for digit in digits {
                guard let code = keyCode(for: digit) else { continue }
                let text = Array(String(digit).utf16)
                for keyDown in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: keyDown) else { continue }
                    event.flags = []
                    // Makes the result a digit on layouts whose digit row needs Shift.
                    event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text)
                    post(event)
                }
                usleep(15_000) // lets six-box inputs move focus to the next box
            }
            DispatchQueue.main.async { completion(true) }
        }
    }

    /// The shortcut's own modifiers would turn the digits into shortcuts in the target app.
    private static func waitForModifierRelease() {
        let deadline = Date().addingTimeInterval(1)
        while !CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty, Date() < deadline {
            usleep(20_000)
        }
    }
}
