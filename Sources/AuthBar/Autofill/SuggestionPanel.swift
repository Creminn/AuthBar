import AppKit
import SwiftUI

/// The small floating panel shown next to a code field. As a suggestion it never takes
/// keyboard focus; as the account list it does, so its search box works.
final class SuggestionPanel {
    struct Row: Identifiable {
        let account: Account
        /// Nil for an account with no link to the site (only shown in the account list).
        let kind: Candidate.Kind?
        var id: UUID { account.id }
    }

    static let width: CGFloat = 300
    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 8

    private let panel = Panel()
    private var resignObserver: NSObjectProtocol?
    private(set) var isShowingSuggestion = false
    private(set) var isShowingPicker = false
    /// Restarted whenever the panel appears, changes what it shows, or moves.
    private var clicks = ClickGuard()

    init() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            // Clicking elsewhere dismisses the account list.
            if self?.isShowingPicker == true { self?.panel.onCancel?() }
        }
    }

    deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    /// `rows` are accounts already used on this site; an empty `rows` shows the single "Hesap seç" row.
    func showSuggestion(rows: [Row], siteName: String, near frame: CGRect?,
                        onPick: @escaping (Account) -> Void, onChoose: @escaping () -> Void,
                        onClose: @escaping () -> Void) {
        isShowingSuggestion = true
        isShowingPicker = false
        panel.allowsKey = false
        panel.onCancel = nil
        present(SuggestionView(rows: rows, siteName: siteName,
                               onPick: { [weak self] account in self?.ifSettled { onPick(account) } },
                               onChoose: { [weak self] in self?.ifSettled(onChoose) },
                               onClose: onClose), near: frame)
        panel.orderFrontRegardless()
    }

    /// `onForget` undoes the link between this site and an account marked as used on it.
    func showPicker(rows: [Row], siteName: String, near frame: CGRect?,
                    onPick: @escaping (Account) -> Void, onForget: @escaping (Account) -> Void,
                    onCancel: @escaping () -> Void) {
        isShowingSuggestion = false
        isShowingPicker = true
        panel.allowsKey = true
        panel.onCancel = onCancel
        // Return in the search box is deliberate; a click may be the tail of a double-click.
        present(PickerView(rows: rows, siteName: siteName, onPick: onPick,
                           onClick: { [weak self] account in self?.ifSettled { onPick(account) } },
                           onForget: { [weak self] account in self?.ifSettled { onForget(account) } }), near: frame)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Follows the field when the page scrolls or the window moves.
    func move(near frame: CGRect?) {
        guard panel.isVisible else { return }
        let origin = Self.origin(for: panel.frame.size, near: frame)
        guard origin != panel.frame.origin else { return }
        clicks.moved()
        panel.setFrameOrigin(origin)
    }

    func hide() {
        isShowingSuggestion = false
        isShowingPicker = false
        panel.onCancel = nil
        panel.orderOut(nil)
    }

    private func ifSettled(_ action: () -> Void) {
        if clicks.accepts() { action() }
    }

    private func present<Content: View>(_ content: Content, near frame: CGRect?) {
        clicks = ClickGuard()
        let host = FirstClickHostingView(rootView: content)
        let size = host.fittingSize
        panel.contentView = host
        panel.setFrame(CGRect(origin: Self.origin(for: size, near: frame), size: size), display: true)
    }

    // MARK: What the suggestion shows

    enum Entry: Equatable {
        /// "Hesap seç": no account has been used on this site yet.
        case choose
        case account(UUID)
        /// "Başka hesap": opens the account list from a suggestion that names accounts.
        case other
    }

    static func entries(for rows: [Row]) -> [Entry] {
        rows.isEmpty ? [.choose] : rows.map { .account($0.id) } + [.other]
    }

    // MARK: Selection in the account list

    enum ArrowKey { case up, down }

    /// The top row starts selected only when that account was already used on this site.
    /// Otherwise Return does nothing until the user moves the selection or searches.
    static func initialSelection(for rows: [Row]) -> Int? {
        rows.first?.kind == .remembered ? 0 : nil
    }

    static func selection(after key: ArrowKey, from current: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        switch key {
        case .down: return min((current ?? -1) + 1, count - 1)
        case .up: return current.map { max($0 - 1, 0) }
        }
    }

    // MARK: Placement

    /// `frame` is in Accessibility coordinates (origin top left of the primary display); the
    /// result is a Cocoa window origin. Nil places the panel at the mouse pointer.
    static func origin(for size: CGSize, near frame: CGRect?) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        guard let frame else {
            let mouse = NSEvent.mouseLocation
            let field = CGRect(x: mouse.x, y: primaryHeight - mouse.y, width: 0, height: 0)
            return origin(for: size, near: field, primaryHeight: primaryHeight, visibleFrame: visibleFrame(containing: mouse))
        }
        let center = CGPoint(x: frame.midX, y: primaryHeight - frame.midY)
        return origin(for: size, near: frame, primaryHeight: primaryHeight, visibleFrame: visibleFrame(containing: center))
    }

    /// Just below the field; above it when that would leave the screen; kept inside horizontally.
    static func origin(for size: CGSize, near field: CGRect, primaryHeight: CGFloat, visibleFrame: CGRect) -> CGPoint {
        var y = primaryHeight - field.maxY - gap - size.height
        if y < visibleFrame.minY { y = primaryHeight - field.minY + gap }
        let x = min(max(field.minX, visibleFrame.minX + margin), visibleFrame.maxX - size.width - margin)
        return CGPoint(x: x, y: y)
    }

    private static func visibleFrame(containing point: CGPoint) -> CGRect {
        (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }
}

private final class Panel: NSPanel {
    var allowsKey = false
    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // Keeps live codes out of screenshots and screen sharing where the system honors it.
        sharingType = .none
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Escape.
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Lets a click act on a row even though the panel is not the key window.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) { super.init(rootView: rootView) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Site names are cut at the front (`.truncationMode(.head)`) when they do not fit: the end of
// an address says whose it is ("…session-verify.example.net", not "accounts.google.com.sig…").
private let shortcutHint = "⌃⌥A"

private struct PanelBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(width: SuggestionPanel.width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }
}

private struct KeyCap: View {
    var body: some View {
        Text(shortcutHint).font(.caption2).foregroundStyle(.secondary)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
    }
}

private struct SuggestionView: View {
    let rows: [SuggestionPanel.Row]
    let siteName: String
    let onPick: (Account) -> Void
    let onChoose: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(SuggestionPanel.entries(for: rows).enumerated()), id: \.offset) { index, entry in
                if index > 0 { Divider() }
                switch entry {
                case .choose:
                    chooseRow
                case .account(let id):
                    if let row = rows.first(where: { $0.id == id }) { accountRow(row, isFirst: index == 0) }
                case .other:
                    otherRow
                }
            }
        }
        .modifier(PanelBackground())
    }

    private var otherRow: some View {
        HStack {
            Text("Başka hesap…").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture(perform: onChoose)
        .accessibilityAddTraits(.isButton)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                .frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Kapat")
    }

    private var chooseRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield").foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("Hesap seç").font(.headline)
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 4)
            KeyCap()
            closeButton
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture(perform: onChoose)
    }

    private func accountRow(_ row: SuggestionPanel.Row, isFirst: Bool) -> some View {
        let a = row.account
        return HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill").foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(a.title).font(.headline).lineLimit(1)
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                if !a.subtitle.isEmpty {
                    Text(a.subtitle).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = TOTP.remaining(a, at: context.date)
                HStack(spacing: 6) {
                    Text(TOTP.formatted(TOTP.code(for: a, at: context.date)))
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(left <= 5 ? .red : .primary)
                    ZStack {
                        Circle().stroke(.quaternary, lineWidth: 2.5)
                        Circle().trim(from: 0, to: CGFloat(left) / CGFloat(a.period))
                            .stroke(left <= 5 ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 16, height: 16)
                }
            }
            if isFirst {
                KeyCap()
                closeButton
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { onPick(a) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private struct PickerView: View {
    let rows: [SuggestionPanel.Row]
    let siteName: String
    /// Return in the search box.
    let onPick: (Account) -> Void
    /// A click on a row.
    let onClick: (Account) -> Void
    let onForget: (Account) -> Void

    @State private var search = ""
    @State private var selection: Int?
    @FocusState private var searchFocused: Bool

    init(rows: [SuggestionPanel.Row], siteName: String, onPick: @escaping (Account) -> Void,
         onClick: @escaping (Account) -> Void, onForget: @escaping (Account) -> Void) {
        self.rows = rows
        self.siteName = siteName
        self.onPick = onPick
        self.onClick = onClick
        self.onForget = onForget
        _selection = State(initialValue: SuggestionPanel.initialSelection(for: rows))
    }

    private static let rowHeight: CGFloat = 40
    private static let visibleRows = 6

    private var filtered: [SuggestionPanel.Row] {
        search.isEmpty ? rows : rows.filter {
            $0.account.title.localizedCaseInsensitiveContains(search) || $0.account.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        let filtered = filtered
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield").foregroundStyle(Color.accentColor)
                TextField("Hesap ara", text: $search)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit { if let selection, filtered.indices.contains(selection) { onPick(filtered[selection].account) } }
                    .onKeyPress(.downArrow) {
                        selection = SuggestionPanel.selection(after: .down, from: selection, count: filtered.count)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        selection = SuggestionPanel.selection(after: .up, from: selection, count: filtered.count)
                        return .handled
                    }
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            .padding(10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, row in
                            pickerRow(row, selected: index == selection)
                                .id(row.id)
                                .onTapGesture { onClick(row.account) }
                        }
                    }
                }
                .frame(height: Self.rowHeight * CGFloat(Self.visibleRows))
                .onChange(of: selection) { _, new in
                    if let new, filtered.indices.contains(new) { proxy.scrollTo(filtered[new].id) }
                }
            }
        }
        .modifier(PanelBackground())
        .onAppear { searchFocused = true }
        // Searching is a choice: the best match is selected. Clearing the search starts over.
        .onChange(of: search) { _, new in
            selection = new.isEmpty ? SuggestionPanel.initialSelection(for: rows) : (self.filtered.isEmpty ? nil : 0)
        }
    }

    private func pickerRow(_ row: SuggestionPanel.Row, selected: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.account.title).font(.body.weight(.medium)).lineLimit(1)
                if !row.account.subtitle.isEmpty {
                    Text(row.account.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            switch row.kind {
            case .remembered:
                Text("bu sitede kullanıldı").font(.caption2).foregroundStyle(.secondary)
                Button("Unut") { onForget(row.account) }
                    .buttonStyle(.plain).font(.caption2).foregroundStyle(Color.accentColor)
                    .help("Bu hesabı bu site için unut")
            case .guess: Text("ilk kullanım").font(.caption2).foregroundStyle(.orange)
            case nil: EmptyView()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear)
        .contentShape(Rectangle())
    }
}
