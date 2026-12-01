import SwiftUI
import AVFoundation

/// Reads QR codes live from the Mac's camera. Frames are processed in memory and never stored.
final class CameraScanner: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum State { case starting, running, denied, unavailable }

    @Published private(set) var state = State.starting
    let previewLayer: AVCaptureVideoPreviewLayer
    /// Called on the main thread with QR contents not yet seen by this scanner.
    var onCodes: (([String]) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "local.authbar.camera")
    // Only touched on `queue`.
    private var active = false
    private var seen = Set<String>()

    override init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        super.init()
    }

    func start() {
        queue.async { self.active = true }
        // Returns immediately if the user has already answered the permission prompt.
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            guard granted else { self.publish(.denied); return }
            self.queue.async {
                // The view may have been closed while the permission prompt was up.
                guard self.active else { return }
                guard self.configure() else { self.publish(.unavailable); return }
                self.session.startRunning()
                self.publish(self.session.isRunning ? .running : .unavailable)
            }
        }
    }

    func stop() {
        onCodes = nil
        queue.async {
            self.active = false
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func publish(_ new: State) {
        DispatchQueue.main.async {
            // Mirror only the preview, so moving the phone feels natural.
            if new == .running, let c = self.previewLayer.connection, c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = true
            }
            self.state = new
        }
    }

    private func configure() -> Bool {
        if !session.inputs.isEmpty { return true }
        // Prefer the built-in camera; the system default may be an iPhone (Continuity Camera),
        // which is usually the device displaying the QR.
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        // Export QRs are dense, so use the highest quality available.
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        session.addInput(input)
        session.addOutput(output)
        if let c = output.connection(with: .video), c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard active, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let fresh = Importer.qrStrings(in: buffer).filter { seen.insert($0).inserted }
        guard !fresh.isEmpty else { return }
        DispatchQueue.main.async { self.onCodes?(fresh) }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer // set before wantsLayer: makes it a layer-hosting view
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct CameraScanView: View {
    let message: String
    let onCodes: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = CameraScanner()

    var body: some View {
        VStack(spacing: 12) {
            Text("QR kodu kameraya göster").font(.headline)
            ZStack {
                Color.black
                switch scanner.state {
                case .starting:
                    ProgressView().colorScheme(.dark)
                case .running:
                    CameraPreview(layer: scanner.previewLayer)
                case .denied:
                    VStack(spacing: 10) {
                        Text("Kamera izni verilmedi.").foregroundStyle(.white)
                        Button("Sistem Ayarları'nı aç") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        }
                    }
                case .unavailable:
                    Text("Kamera kullanılamıyor.").foregroundStyle(.white)
                }
            }
            .frame(width: 480, height: 270)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(message.isEmpty ? "Birden fazla QR varsa hepsini sırayla göster." : message)
                .font(.callout)
                .foregroundStyle(message.isEmpty ? Color.secondary : Color.blue)
            Button("Bitti") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(20)
        .onAppear {
            scanner.onCodes = onCodes
            scanner.start()
        }
        .onDisappear { scanner.stop() }
    }
}
