import ApplicationServices
import Foundation

#if DEBUG
/// `AuthBar --probe [seconds]` prints what the focus watcher sees and how the detector judges
/// it, for tuning the clue lists against real pages. It prints no account data and never types.
///
/// Debug builds only. In the app people install, any program could start AuthBar with this
/// flag and read, through AuthBar's own Accessibility permission, which pages the user is on.
enum AutofillProbe {
    static func runIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--probe") else { return }
        let seconds = arguments.indices.contains(flag + 1) ? Double(arguments[flag + 1]) ?? 30 : 30
        setvbuf(stdout, nil, _IOLBF, 0)
        guard AXIsProcessTrusted() else {
            print("Accessibility permission is missing for the process that started this probe.")
            exit(1)
        }
        print("Watching focused fields for \(Int(seconds)) s. Field contents are never read.")
        let watcher = FocusWatcher { print(describe($0?.snapshot)) }
        watcher.start()
        RunLoop.main.run(until: Date().addingTimeInterval(min(max(seconds, 1), 300)))
        watcher.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)) // lets stop() hand the browser switch back
        exit(0)
    }

    static func describe(_ snapshot: FieldSnapshot?) -> String {
        guard let f = snapshot else { return "no text field focused" }
        func quoted(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "-" }
        let frame = f.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
        let line = [
            "code-field=\(OTPFieldDetector.isCodeField(f) ? "yes" : "no")",
            "site=\(SiteKey(snapshot: f)?.storageKey ?? "(none)")", "web=\(f.inWebContent)",
            "path=\(quoted(f.pagePath))", "title=\(quoted(f.pageTitle))",
            "role=\(f.role)", "subrole=\(f.subrole ?? "-")", "id=\(quoted(f.domID))", "classes=\(f.domClasses)",
            "placeholder=\(quoted(f.placeholder))", "label=\(quoted(f.label))", "boxes=\(f.rowBoxCount)", "frame=\(frame)",
        ].joined(separator: " ")
        // Page text is untrusted: keep escape sequences out of the terminal.
        return String(String.UnicodeScalarView(line.unicodeScalars.filter { $0.properties.generalCategory != .control }))
    }
}
#endif
