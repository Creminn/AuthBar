import SwiftUI
import AppKit
import ServiceManagement

@main
struct AuthBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate!
    let store = AccountStore()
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
        let host = NSHostingController(rootView: MenuContent().environmentObject(store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        updateTitle()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateTitle() }
        RunLoop.main.add(timer!, forMode: .common)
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

struct MenuContent: View {
    @EnvironmentObject var store: AccountStore
    @State private var search = ""
    @State private var copiedID: UUID?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var filtered: [Account] {
        search.isEmpty ? store.sortedAccounts : store.sortedAccounts.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.accounts.count > 5 {
                TextField("Ara", text: $search).textFieldStyle(.roundedBorder).padding(10)
                Divider()
            }
            if store.accounts.isEmpty {
                Text("Henüz hesap yok.\nGoogle Authenticator → Hesapları aktar ile QR'ı içe aktar.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(20)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(filtered) { a in row(a); Divider() }
                    }
                }
                .frame(height: min(CGFloat(filtered.count) * 78, 420))
            }
            Divider()
            HStack {
                Button("Hesap ekle…") {
                    AppDelegate.shared.showImport()
                }
                Spacer()
                Toggle("Girişte aç", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: launchAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
                Button("Çık") { NSApp.terminate(nil) }
            }
            .padding(10)
        }
        .frame(width: 320)
    }

    private func row(_ a: Account) -> some View {
        let code = TOTP.code(for: a, at: store.now)
        let left = TOTP.remaining(a, at: store.now)
        return HStack {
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
                    .foregroundStyle(store.isFavorite(a) ? Color.yellow : Color.secondary)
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
            Divider()
            Button("Sil", role: .destructive) { store.delete(a) }
        }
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
        let added = store.add(found)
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
