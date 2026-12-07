import AppKit
import ApplicationServices

/// Follows keyboard focus in other apps through the Accessibility API and describes the
/// focused text field. Reads descriptive facts only: a field's contents (`AXValue`) are never read.
final class FocusWatcher {
    struct Focus {
        let snapshot: FieldSnapshot
        let element: AXUIElement
        let pid: pid_t
    }

    private static let interval: TimeInterval = 0.4
    /// Per-call limit, so a hung app cannot stall the watcher.
    private static let messagingTimeout: Float = 0.25
    /// Pages can nest elements as deep as they like; past this the surroundings count as unknown.
    private static let maxAncestors = 400
    private static let maxSiblingsExamined = 40
    private static let maxBoxWidth: CGFloat = 80
    private static let maxTextLength = 200
    private static let exposeAttribute = "AXEnhancedUserInterface"
    private static let exposedKey = "autofillExposedBrowsers"

    private let onChange: (Focus?) -> Void
    private let queue = DispatchQueue(label: "local.authbar.focus-watcher", qos: .userInitiated)
    private let systemWide = AXUIElementCreateSystemWide()

    private struct FrontApp {
        let element: AXUIElement
        let pid: pid_t
        let bundleID: String
        let opensWebLinks: Bool
        let launched: TimeInterval
    }

    // Only touched on `queue`.
    private var timer: DispatchSourceTimer?
    private var last: Focus?
    /// Facts about running apps that do not change while they run.
    private var apps: [pid_t: (bundleID: String, opensWebLinks: Bool, launched: TimeInterval)] = [:]
    /// Which browsers were asked to expose page content. Saved, so that a browser switched
    /// on before AuthBar was quit or killed is still handed back by the next run.
    private var pageContent: PageContentSwitch
    private let defaults: UserDefaults

    /// `onChange` runs on the main queue: a newly focused text field, the same one after it
    /// moved, or nil when focus is not on a text field.
    init(defaults: UserDefaults = .standard, onChange: @escaping (Focus?) -> Void) {
        self.defaults = defaults
        self.onChange = onChange
        pageContent = PageContentSwitch(ours: PageContentSwitch.decode(defaults.object(forKey: Self.exposedKey)))
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            AXUIElementSetMessagingTimeout(systemWide, Self.messagingTimeout)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: Self.interval, leeway: .milliseconds(50))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Also gives back the page-content switch to every browser it was taken from. `wait`
    /// is for quitting, when the process ends before queued work would run.
    func stop(wait: Bool = false) {
        let work = { [self] in
            timer?.cancel()
            timer = nil
            last = nil
            handBackPageContent()
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    /// Where keyboard focus is now, whatever kind of element has it: the app, and the site
    /// key for it (nil when it cannot be tied to a site).
    func currentSite(_ completion: @escaping ((site: SiteKey?, pid: pid_t)?) -> Void) {
        queue.async { [self] in
            let result = site()
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// True when `element` has keyboard focus and its app is the one in front.
    func isFocused(_ element: AXUIElement, pid: pid_t, _ completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let same = hasFocus(element, pid: pid)
            DispatchQueue.main.async { completion(same) }
        }
    }

    /// `currentSite` and `isFocused` answered at once, for the last check before typing.
    /// They wait for the watcher's queue, so they are not for the main queue.
    func currentSiteNow() -> (site: SiteKey?, pid: pid_t)? {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync { site() }
    }

    func isFocusedNow(_ element: AXUIElement, pid: pid_t) -> Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync { hasFocus(element, pid: pid) }
    }

    private func site() -> (site: SiteKey?, pid: pid_t)? {
        guard let app = focusedApp() else { return nil }
        var snapshot = FieldSnapshot(role: "", appOpensWebLinks: app.opensWebLinks, bundleID: app.bundleID)
        if let focused = element(app.element, kAXFocusedUIElementAttribute) {
            addSurroundings(of: focused, app: app, to: &snapshot)
        }
        return (SiteKey(snapshot: snapshot), app.pid)
    }

    /// The app must be in front as well: an app keeps a focused element of its own while
    /// another app has the keyboard.
    private func hasFocus(_ element: AXUIElement, pid: pid_t) -> Bool {
        guard let app = focusedApp(), app.pid == pid,
              let focused = self.element(app.element, kAXFocusedUIElementAttribute) else { return false }
        return CFEqual(focused, element)
    }

    // MARK: Surroundings

    /// What a climb from the focused element towards the top of its app found.
    enum Surroundings: Equatable {
        /// A web page, `at` steps up; zero when the page itself has focus.
        case page(at: Int)
        /// The climb reached the application without meeting a page.
        case native
        /// The climb was cut off or a read failed, so a page may still be above.
        case unknown
    }

    /// `rolesUpward` starts at the focused element; nil stands for a role that could not be read.
    /// The nearest page wins, so a field in a frame belongs to the frame.
    static func surroundings(rolesUpward roles: [String?], truncated: Bool) -> Surroundings {
        if let index = roles.firstIndex(of: "AXWebArea") { return .page(at: index) }
        let top = roles.last.flatMap { $0 }
        return !truncated && top == kAXApplicationRole as String ? .native : .unknown
    }

    // MARK: Row boxes

    /// How many of `frames` sit on the same row as `frame` with the same small size: six for
    /// a six-box code input. Zero when `frame` is too wide to be a one-character box.
    static func rowBoxCount(of frame: CGRect, among frames: [CGRect]) -> Int {
        guard frame.width <= maxBoxWidth else { return 0 }
        return frames.filter {
            abs($0.minY - frame.minY) <= 2 && abs($0.width - frame.width) <= 2 && abs($0.height - frame.height) <= 2
        }.count
    }

    // MARK: Polling

    private func tick() {
        guard let app = focusedApp(), app.pid != getpid() else { return report(nil) }
        exposePageContent(of: app)
        guard let focused = element(app.element, kAXFocusedUIElementAttribute),
              let role = string(focused, kAXRoleAttribute), OTPFieldDetector.eligibleRoles.contains(role) else {
            return report(nil)
        }
        if let last, last.pid == app.pid, CFEqual(last.element, focused) {
            // Same field: only follow it when the page scrolls or the window moves.
            let frame = frame(of: focused)
            guard frame != last.snapshot.frame else { return }
            var snapshot = last.snapshot
            snapshot.frame = frame
            return report(Focus(snapshot: snapshot, element: focused, pid: app.pid))
        }
        report(Focus(snapshot: snapshot(of: focused, role: role, app: app), element: focused, pid: app.pid))
    }

    private func report(_ focus: Focus?) {
        if focus == nil && last == nil { return }
        last = focus
        DispatchQueue.main.async { [onChange] in onChange(focus) }
    }

    private func focusedApp() -> FrontApp? {
        guard let app = element(systemWide, kAXFocusedApplicationAttribute) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success else { return nil }
        if apps[pid] == nil {
            if apps.count > 64 { apps = [:] }
            let running = NSRunningApplication(processIdentifier: pid)
            apps[pid] = (running?.bundleIdentifier ?? "", Browsers.opensWebLinks(running?.bundleURL), Self.launchTime(of: running))
        }
        let facts = apps[pid] ?? ("", false, 0)
        return FrontApp(element: app, pid: pid, bundleID: facts.bundleID, opensWebLinks: facts.opensWebLinks,
                        launched: facts.launched)
    }

    private static func launchTime(of app: NSRunningApplication?) -> TimeInterval {
        app?.launchDate?.timeIntervalSince1970 ?? 0
    }

    private func exposePageContent(of app: FrontApp) {
        guard Browsers.chromium.contains(app.bundleID) else { return }
        let browser = PageContentSwitch.Browser(pid: app.pid, launched: app.launched)
        guard pageContent.needsLook(browser) else { return }
        let alreadyOn = (attribute(app.element, Self.exposeAttribute) as? Bool) ?? false
        guard pageContent.shouldAsk(browser, alreadyOn: alreadyOn) else { return }
        let result = AXUIElementSetAttributeValue(app.element, Self.exposeAttribute as CFString, kCFBooleanTrue)
        pageContent.asked(browser, succeeded: result == .success)
        savePageContent()
    }

    private func handBackPageContent() {
        for browser in pageContent.toHandBack {
            let running = NSRunningApplication(processIdentifier: browser.pid)
            let stillThere = running.map {
                Browsers.chromium.contains($0.bundleIdentifier ?? "") && Self.launchTime(of: $0) == browser.launched
            } ?? false
            // Gone, or its process number went to another program: nothing to hand back.
            guard stillThere else { pageContent.handedBack(browser); continue }
            let element = AXUIElementCreateApplication(browser.pid)
            if AXUIElementSetAttributeValue(element, Self.exposeAttribute as CFString, kCFBooleanFalse) == .success {
                pageContent.handedBack(browser)
            }
        }
        pageContent.reset()
        savePageContent()
    }

    private func savePageContent() {
        let stored = pageContent.stored
        if stored != (defaults.stringArray(forKey: Self.exposedKey) ?? []) { defaults.set(stored, forKey: Self.exposedKey) }
    }

    // MARK: Snapshot

    private func snapshot(of field: AXUIElement, role: String,
                          app: FrontApp) -> FieldSnapshot {
        var snapshot = FieldSnapshot(role: role, appOpensWebLinks: app.opensWebLinks, bundleID: app.bundleID)
        snapshot.subrole = string(field, kAXSubroleAttribute)
        snapshot.domID = string(field, "AXDOMIdentifier")
        snapshot.domClasses = ((attribute(field, "AXDOMClassList") as? [String]) ?? []).prefix(20).map { String($0.prefix(Self.maxTextLength)) }
        snapshot.placeholder = string(field, kAXPlaceholderValueAttribute)
        snapshot.help = string(field, kAXHelpAttribute)
        var labels = [string(field, kAXTitleAttribute), string(field, kAXDescriptionAttribute)]
        if let title = element(field, kAXTitleUIElementAttribute) {
            labels.append(string(title, kAXTitleAttribute))
            // A label's text lives in its value. Only static text is read this way, never a field.
            if string(title, kAXRoleAttribute) == kAXStaticTextRole { labels.append(string(title, kAXValueAttribute)) }
        }
        let label = labels.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        snapshot.label = label.isEmpty ? nil : label
        snapshot.frame = frame(of: field)
        if let frame = snapshot.frame, frame.width <= Self.maxBoxWidth {
            snapshot.rowBoxCount = Self.rowBoxCount(of: frame, among: siblingFieldFrames(of: field))
        }

        addSurroundings(of: field, app: app, to: &snapshot)
        return snapshot
    }

    /// Fills in whether `element` sits in a web page and which one, climbing from the element
    /// itself (with no field focused, the page is what has focus).
    private func addSurroundings(of element: AXUIElement, app: FrontApp,
                                 to snapshot: inout FieldSnapshot) {
        var chain: [AXUIElement] = [], roles: [String?] = []
        var current: AXUIElement? = element
        var truncated = false
        while let node = current {
            guard chain.count < Self.maxAncestors else { truncated = true; break }
            let role = string(node, kAXRoleAttribute)
            chain.append(node)
            roles.append(role)
            if role == "AXWebArea" || role == kAXApplicationRole as String { break }
            current = self.element(node, kAXParentAttribute)
        }
        switch Self.surroundings(rolesUpward: roles, truncated: truncated) {
        case .page(let index):
            let page = chain[index]
            let url = attribute(page, kAXURLAttribute) as? URL
            snapshot.inWebContent = true
            snapshot.scheme = url?.scheme
            snapshot.host = url?.host
            snapshot.port = url?.port
            snapshot.pagePath = url.map { String($0.path.prefix(Self.maxTextLength)) }
            snapshot.pageTitle = string(page, kAXTitleAttribute)
            return
        case .native:
            snapshot.ancestryComplete = true
        case .unknown:
            snapshot.ancestryComplete = false
        }
        if let window = self.element(app.element, kAXFocusedWindowAttribute) {
            snapshot.pageTitle = string(window, kAXTitleAttribute)
        }
    }

    /// Frames of the text fields next to `field`: its siblings, or, when each box is wrapped
    /// on its own, its parent's siblings' children.
    private func siblingFieldFrames(of field: AXUIElement) -> [CGRect] {
        guard let parent = element(field, kAXParentAttribute) else { return [] }
        var examined = 0
        func fieldFrames(in elements: [AXUIElement]) -> [CGRect] {
            elements.compactMap { element -> CGRect? in
                guard examined < Self.maxSiblingsExamined else { return nil }
                examined += 1
                guard let role = string(element, kAXRoleAttribute), OTPFieldDetector.eligibleRoles.contains(role) else { return nil }
                return frame(of: element)
            }
        }
        let siblings = fieldFrames(in: children(of: parent))
        if siblings.count > 1 { return siblings }
        guard let grandparent = element(parent, kAXParentAttribute) else { return siblings }
        return children(of: grandparent).prefix(12).flatMap { fieldFrames(in: Array(children(of: $0).prefix(4))) }
    }

    // MARK: Accessibility helpers

    private func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func string(_ element: AXUIElement, _ name: String) -> String? {
        (attribute(element, name) as? String).map { String($0.prefix(Self.maxTextLength)) }
    }

    private func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(position, to: AXValue.self), .cgPoint, &origin),
              AXValueGetValue(unsafeBitCast(size, to: AXValue.self), .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
