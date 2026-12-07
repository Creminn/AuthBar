import SwiftUI
import AppKit
import ServiceManagement

@main
struct AuthBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        #if DEBUG
        AutofillProbe.runIfRequested()
        #endif
    }

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate!
    let store = AccountStore()
    private(set) var autofill: AutofillController!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var importWindow: NSWindow?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: "AuthBar")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.action = #selector(togglePopover)
            button.target = self
        }
        autofill = AutofillController(store: store)
        let host = NSHostingController(rootView: MenuContent().environmentObject(store).environmentObject(autofill))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        updateTitle()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateTitle() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        autofill?.shutdown()
    }

    private func updateTitle() {
        let title = store.pinned.map { " " + TOTP.formatted(TOTP.code(for: $0)) } ?? ""
        if statusItem.button?.title != title { statusItem.button?.title = title }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func showImport() {
        popover.performClose(nil)
        if importWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ImportView().environmentObject(store)))
            w.title = "Hesap Ekle"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            importWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        importWindow?.makeKeyAndOrderFront(nil)
    }
}

private extension Color {
    static let neonBlue = Color(red: 0.0, green: 0.64, blue: 1.0)
}

struct MenuContent: View {
    @EnvironmentObject var store: AccountStore
    @EnvironmentObject var autofill: AutofillController
    @State private var search = ""
    @State private var copiedID: UUID?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    @State private var rowFrames: [UUID: CGRect] = [:]
    @GestureState private var draggingID: UUID?

    private func filtered(favorite: Bool) -> [Account] {
        let all = store.accounts(favorite: favorite)
        return search.isEmpty ? all : all.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        let favorites = filtered(favorite: true), others = filtered(favorite: false)
        let showHeaders = !favorites.isEmpty && !others.isEmpty
        VStack(spacing: 0) {
            if store.accounts.count > 5 {
                TextField("Ara", text: $search).textFieldStyle(.roundedBorder).padding(10)
                Divider()
            }
            if let error = store.loadError {
                VStack(spacing: 10) {
                    Image(systemName: "lock.trianglebadge.exclamationmark").font(.title).foregroundStyle(.orange)
                    Text("Hesaplar açılamadı").font(.headline)
                    Text("\(error)\n\nMevcut hesapların üzerine yazılmaması için ekleme ve silme kapatıldı. Anahtar Zinciri izni istenirse \"Her Zaman İzin Ver\"i seç.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Tekrar dene") { store.reload() }
                }
                .padding(20)
            } else if store.accounts.isEmpty {
                Text("Henüz hesap yok.\nGoogle Authenticator → Hesapları aktar ile QR'ı içe aktar.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(20)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        if showHeaders { header("Favoriler") }
                        ForEach(favorites) { a in row(a); Divider() }
                        if showHeaders { header("Diğerleri") }
                        ForEach(others) { a in row(a); Divider() }
                    }
                    .coordinateSpace(.named("accounts"))
                }
                .frame(height: min(CGFloat(favorites.count + others.count) * 78 + (showHeaders ? 48 : 0), 420))
            }
            if let error = store.saveError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true).padding(10)
            }
            Divider()
            HStack {
                Button("Hesap ekle…") {
                    AppDelegate.shared.showImport()
                }
                .disabled(store.loadError != nil)
                Spacer()
                Toggle("Girişte aç", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: launchAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
                Button("Çık") { NSApp.terminate(nil) }
            }
            .padding(10)
            autofillRow
        }
        .frame(width: 320)
    }

    private var autofillRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("Otomatik doldur", isOn: $autofill.isEnabled)
                    .toggleStyle(.checkbox)
                    .help("Bir doğrulama kodu alanına odaklanınca kodu alanın yanında önerir.")
                Text("⌃⌥A").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            if autofill.needsPermission {
                HStack(alignment: .firstTextBaseline) {
                    Text("Otomatik doldurma için Erişilebilirlik izni gerekli.")
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Ayarları aç") { autofill.openAccessibilitySettings() }.controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: 24)
    }

    /// Hidden while searching or when the group has nothing to reorder.
    private func canReorder(_ group: [Account]) -> Bool { search.isEmpty && group.count > 1 }

    private func dragHandle(_ a: Account) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.caption).foregroundStyle(.secondary)
            .frame(width: 16, height: 40)
            .contentShape(Rectangle())
            .help("Sıralamak için sürükle")
            .accessibilityHidden(true) // the context menu offers the same moves
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("accounts"))
                    .updating($draggingID) { _, id, _ in id = a.id }
                    .onChanged { drag(a, toY: $0.location.y) }
            )
    }

    /// Moves `a` past every neighbor in its group whose midpoint the pointer has crossed.
    private func drag(_ a: Account, toY y: CGFloat) {
        let group = store.group(of: a)
        guard let from = group.firstIndex(where: { $0.id == a.id }) else { return }
        var to = from
        while to + 1 < group.count, let f = rowFrames[group[to + 1].id], y > f.midY { to += 1 }
        if to == from {
            while to > 0, let f = rowFrames[group[to - 1].id], y < f.midY { to -= 1 }
        }
        if to != from { withAnimation(.snappy(duration: 0.2)) { store.move(a, to: to) } }
    }

    @ViewBuilder
    private func moveButtons(_ a: Account, in group: [Account]) -> some View {
        if canReorder(group), let i = group.firstIndex(where: { $0.id == a.id }) {
            let last = group.count - 1
            Divider()
            Button("Yukarı taşı") { withAnimation { store.move(a, to: i - 1) } }.disabled(i == 0)
            Button("Aşağı taşı") { withAnimation { store.move(a, to: i + 1) } }.disabled(i == last)
            Button("En üste taşı") { withAnimation { store.move(a, to: 0) } }.disabled(i == 0)
            Button("En alta taşı") { withAnimation { store.move(a, to: last) } }.disabled(i == last)
        }
    }

    private func row(_ a: Account) -> some View {
        let code = TOTP.code(for: a, at: store.now)
        let left = TOTP.remaining(a, at: store.now)
        let group = store.group(of: a)
        return HStack {
            if canReorder(group) { dragHandle(a) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(a.title).font(.headline).lineLimit(1)
                    if store.pinnedID == a.id.uuidString {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                    }
                }
                if !a.subtitle.isEmpty {
                    Text(a.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(copiedID == a.id ? "Kopyalandı ✓" : TOTP.formatted(code))
                    .font(.system(size: 22, weight: .semibold, design: .monospaced))
                    .foregroundStyle(copiedID == a.id ? .green : (left <= 5 ? .red : .primary))
            }
            Spacer()
            Button {
                withAnimation { store.toggleFavorite(a) }
            } label: {
                Image(systemName: store.isFavorite(a) ? "star.fill" : "star")
                    .foregroundStyle(store.isFavorite(a) ? Color.neonBlue : Color.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(favoriteLabel(a))
            .accessibilityLabel(favoriteLabel(a))
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(left) / CGFloat(a.period))
                    .stroke(left <= 5 ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(left)").font(.caption2).monospacedDigit()
            }
            .frame(width: 26, height: 26)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(rowTint(a))
        .overlay(alignment: .leading) {
            if store.isFavorite(a) { Color.neonBlue.frame(width: 3) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("accounts")) } action: { rowFrames[a.id] = $0 }
        .contentShape(Rectangle())
        .onTapGesture {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
            copiedID = a.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copiedID == a.id { copiedID = nil } }
        }
        .contextMenu {
            Button(favoriteLabel(a)) { withAnimation { store.toggleFavorite(a) } }
            Button(store.pinnedID == a.id.uuidString ? "Bardan kaldır" : "Menü barında göster") {
                store.pinnedID = store.pinnedID == a.id.uuidString ? "" : a.id.uuidString
            }
            moveButtons(a, in: group)
            Divider()
            Button("Sil", role: .destructive) { store.delete(a) }
        }
    }

    private func rowTint(_ a: Account) -> Color {
        if store.isFavorite(a) { return .neonBlue.opacity(draggingID == a.id ? 0.28 : 0.10) }
        return draggingID == a.id ? .primary.opacity(0.10) : .clear
    }

    private func favoriteLabel(_ a: Account) -> String {
        store.isFavorite(a) ? "Favorilerden çıkar" : "Favorilere ekle (üste sabitle)"
    }
}

struct ImportView: View {
    @EnvironmentObject var store: AccountStore
    @State private var uriText = ""
    @State private var issuer = ""
    @State private var name = ""
    @State private var secret = ""
    @State private var message = ""
    @State private var showCamera = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Google Authenticator'dan aktar").font(.headline)
            Text("Telefonda: Google Authenticator → ☰ → Hesapları aktar → Dışa aktar. Çıkan QR'ı Mac'in kamerasına göster. Ya da fotoğrafını Mac'e at (AirDrop vb.) ve seç, panoya kopyala ya da Mac ekranında görünüyorsa \"Ekrandan seç\" ile alanı işaretle.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { message = ""; showCamera = true } label: {
                Label("Kamerayla tara", systemImage: "camera")
            }
            .buttonStyle(.borderedProminent)
            HStack {
                Button("QR görseli seç…", action: pickImage)
                Button("Panodaki görsel", action: fromClipboard)
                Button("Ekrandan seç", action: captureScreen)
            }

            Divider()
            Text("Veya otpauth:// / otpauth-migration:// bağlantısı yapıştır").font(.subheadline)
            TextEditor(text: $uriText).font(.system(.caption, design: .monospaced))
                .frame(height: 60).border(.quaternary)
            Button("Bağlantıyı içe aktar") { report(Importer.parse(uriText)); uriText = "" }
                .disabled(uriText.isEmpty)

            Divider()
            Text("Veya elle ekle").font(.subheadline)
            HStack {
                TextField("Servis (ör. GitHub)", text: $issuer)
                TextField("Hesap", text: $name)
            }
            SecureField("Gizli anahtar (Base32)", text: $secret)
            Button("Ekle") {
                guard let s = Base32.decode(secret) else { message = "Geçersiz gizli anahtar."; return }
                report([Account(issuer: issuer, name: name, secret: s)])
                issuer = ""; name = ""; secret = ""
            }
            .disabled(secret.isEmpty)

            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(.blue)
            }
        }
        .padding(20)
        .frame(width: 440)
        .sheet(isPresented: $showCamera) {
            CameraScanView(message: message) { report($0.flatMap(Importer.parse)) }
        }
    }

    private func report(_ found: [Account]) {
        if found.isEmpty { message = "Geçerli bir TOTP hesabı bulunamadı."; return }
        guard let added = store.add(found) else {
            message = store.loadError ?? store.saveError ?? "Hesaplar kaydedilemedi."
            return
        }
        message = "\(found.count) hesap bulundu, \(added) yeni hesap eklendi."
    }

    private func scan(_ image: NSImage?) {
        guard let image else { message = "Görsel okunamadı."; return }
        let strings = Importer.qrStrings(in: image)
        if strings.isEmpty { message = "Görselde QR kod bulunamadı."; return }
        report(strings.flatMap(Importer.parse))
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let all = panel.urls.compactMap(NSImage.init(contentsOf:)).flatMap(Importer.qrStrings)
        if all.isEmpty { message = "Görsellerde QR kod bulunamadı."; return }
        report(all.flatMap(Importer.parse))
    }

    private func fromClipboard() {
        scan(NSImage(pasteboard: NSPasteboard.general))
    }

    private func captureScreen() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("authbar-qr.png")
        try? FileManager.default.removeItem(at: url)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", url.path]
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(at: url) }
                guard FileManager.default.fileExists(atPath: url.path) else { return }
                scan(NSImage(contentsOf: url))
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        try? p.run()
    }
}
