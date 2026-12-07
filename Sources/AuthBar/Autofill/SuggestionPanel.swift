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

    func showPicker(rows: [Row], siteName: String, near frame: CGRect?,
                    onPick: @escaping (Account) -> Void, onCancel: @escaping () -> Void) {
        isShowingSuggestion = false
        isShowingPicker = true
        panel.allowsKey = true
        panel.onCancel = onCancel
        // Return in the search box is deliberate; a click may be the tail of a double-click.
        present(PickerView(rows: rows, siteName: siteName, onPick: onPick,
                           onClick: { [weak self] account in self?.ifSettled { onPick(account) } }), near: frame)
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
            if rows.isEmpty {
                chooseRow
            } else {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    accountRow(row, isFirst: row.id == rows.first?.id)
                }
            }
        }
        .modifier(PanelBackground())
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
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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

    @State private var search = ""
    @State private var selection = 0
    @FocusState private var searchFocused: Bool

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
                    .onSubmit { if filtered.indices.contains(selection) { onPick(filtered[selection].account) } }
                    .onKeyPress(.downArrow) { selection = min(selection + 1, max(filtered.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { selection = max(selection - 1, 0); return .handled }
                Text(siteName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                    if filtered.indices.contains(new) { proxy.scrollTo(filtered[new].id) }
                }
            }
        }
        .modifier(PanelBackground())
        .onAppear { searchFocused = true }
        .onChange(of: search) { _, _ in selection = 0 }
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
            case .remembered: Text("bu sitede kullanıldı").font(.caption2).foregroundStyle(.secondary)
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
