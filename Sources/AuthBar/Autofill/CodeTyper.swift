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

    /// Characters that are not ASCII digits are skipped. `completion` runs on the main queue.
    static func type(_ digits: String, completion: @escaping () -> Void = {}) {
        DispatchQueue.global(qos: .userInitiated).async {
            waitForModifierRelease()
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
                    event.post(tap: .cghidEventTap)
                }
                usleep(15_000) // lets six-box inputs move focus to the next box
            }
            DispatchQueue.main.async(execute: completion)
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
