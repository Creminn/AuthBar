import Foundation

/// Keeps track of which browsers AuthBar asked to expose page content, so that exactly those
/// are handed back: also when AuthBar was quit or killed before it could do so.
struct PageContentSwitch {
    /// A running browser. The launch time tells a restarted browser, or a process number
    /// that went to another program, from the one AuthBar asked.
    struct Browser: Hashable {
        let pid: Int32
        let launched: TimeInterval
    }

    /// A browser in front is looked at about every 0.4 s, so this is well under a minute.
    static let maxAttempts = 100

    /// Switched on by AuthBar and not handed back yet.
    private(set) var ours: Set<Browser>
    /// Nothing more to do for these until the next `reset`.
    private var settled: Set<Browser> = []
    private var attempts: [Browser: Int] = [:]

    init(ours: Set<Browser> = []) {
        self.ours = ours
    }

    func needsLook(_ browser: Browser) -> Bool { !settled.contains(browser) }

    /// `alreadyOn` is the switch's value now. Already on means AuthBar did it in an earlier
    /// run (then the browser is in `ours`) or someone else did: there is nothing to ask.
    mutating func shouldAsk(_ browser: Browser, alreadyOn: Bool) -> Bool {
        guard needsLook(browser) else { return false }
        if alreadyOn || attempts[browser, default: 0] >= Self.maxAttempts {
            settled.insert(browser)
            return false
        }
        return true
    }

    /// A browser that is still starting up may refuse; it is asked again at the next look.
    mutating func asked(_ browser: Browser, succeeded: Bool) {
        if succeeded {
            ours.insert(browser)
            settled.insert(browser)
        } else {
            attempts[browser, default: 0] += 1
        }
    }

    var toHandBack: [Browser] { ours.sorted { ($0.pid, $0.launched) < ($1.pid, $1.launched) } }

    /// Also for a browser that is gone: there is nothing left to hand back.
    mutating func handedBack(_ browser: Browser) {
        ours.remove(browser)
    }

    /// After a stop every browser is looked at afresh.
    mutating func reset() {
        settled = []
        attempts = [:]
    }

    // MARK: Storage

    var stored: [String] { toHandBack.map { "\($0.pid):\($0.launched)" } }

    /// Anything that is not a list of `pid:launch time` strings is ignored.
    static func decode(_ stored: Any?) -> Set<Browser> {
        Set(((stored as? [Any]) ?? []).compactMap { item -> Browser? in
            guard let parts = (item as? String)?.split(separator: ":", omittingEmptySubsequences: false), parts.count == 2,
                  let pid = Int32(parts[0]), let launched = TimeInterval(parts[1]) else { return nil }
            return Browser(pid: pid, launched: launched)
        })
    }
}
