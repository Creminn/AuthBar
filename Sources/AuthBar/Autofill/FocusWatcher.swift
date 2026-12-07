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

    private let onChange: (Focus?) -> Void
    private let queue = DispatchQueue(label: "local.authbar.focus-watcher", qos: .userInitiated)
    private let systemWide = AXUIElementCreateSystemWide()

    // Only touched on `queue`.
    private var timer: DispatchSourceTimer?
    private var last: Focus?
    private var bundleIDs: [pid_t: String] = [:]
    /// Browsers we asked to expose page content, with the value the switch had before.
    private var exposed: [pid_t: Bool] = [:]

    /// `onChange` runs on the main queue: a newly focused text field, the same one after it
    /// moved, or nil when focus is not on a text field.
    init(onChange: @escaping (Focus?) -> Void) {
        self.onChange = onChange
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

    /// Also gives back the page-content switch to every browser it was taken from.
    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            last = nil
            for (pid, previous) in exposed where !previous {
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), Self.exposeAttribute as CFString, kCFBooleanFalse)
            }
            exposed = [:]
        }
    }

    /// Where keyboard focus is now, whatever kind of element has it: the app, and the site
    /// key for it (nil when it cannot be tied to a site).
    func currentSite(_ completion: @escaping ((site: SiteKey?, pid: pid_t)?) -> Void) {
        queue.async { [self] in
            var result: (site: SiteKey?, pid: pid_t)?
            if let app = focusedApp() {
                var snapshot = FieldSnapshot(role: "", bundleID: app.bundleID)
                if let focused = element(app.element, kAXFocusedUIElementAttribute) {
                    addSurroundings(of: focused, app: app, to: &snapshot)
                }
                result = (SiteKey(snapshot: snapshot), app.pid)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func isFocused(_ element: AXUIElement, pid: pid_t, _ completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let focused = self.element(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
            let same = focused.map { CFEqual($0, element) } ?? false
            DispatchQueue.main.async { completion(same) }
        }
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

    private func focusedApp() -> (element: AXUIElement, pid: pid_t, bundleID: String)? {
        guard let app = element(systemWide, kAXFocusedApplicationAttribute) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success else { return nil }
        if bundleIDs[pid] == nil {
            if bundleIDs.count > 64 { bundleIDs = [:] }
            bundleIDs[pid] = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        }
        return (app, pid, bundleIDs[pid] ?? "")
    }

    private func exposePageContent(of app: (element: AXUIElement, pid: pid_t, bundleID: String)) {
        guard Browsers.chromium.contains(app.bundleID), exposed[app.pid] == nil else { return }
        let previous = (attribute(app.element, Self.exposeAttribute) as? Bool) ?? false
        exposed[app.pid] = previous
        if !previous {
            AXUIElementSetAttributeValue(app.element, Self.exposeAttribute as CFString, kCFBooleanTrue)
        }
    }

    // MARK: Snapshot

    private func snapshot(of field: AXUIElement, role: String,
                          app: (element: AXUIElement, pid: pid_t, bundleID: String)) -> FieldSnapshot {
        var snapshot = FieldSnapshot(role: role, bundleID: app.bundleID)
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
    private func addSurroundings(of element: AXUIElement, app: (element: AXUIElement, pid: pid_t, bundleID: String),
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
            snapshot.host = url?.host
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
