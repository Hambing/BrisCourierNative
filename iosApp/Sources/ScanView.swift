import SwiftUI
import Shared
import AVFoundation

final class ScannerEngine: NSObject, ObservableObject, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "me.happin.bris.scan")
    @Published var torchOn = false
    @Published var torchAvailable = false
    @Published var cameraDenied = false

    var onCode: ((String) -> Void)?

    private var device: AVCaptureDevice?
    private var configured = false
    private var paused = false
    private var lastValue = ""
    private var lastAt = Date(timeIntervalSince1970: 0)

    func start() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized {
            configureAndRun()
        } else if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
                DispatchQueue.main.async {
                    if ok {
                        self?.configureAndRun()
                    } else {
                        self?.cameraDenied = true
                    }
                }
            }
        } else {
            cameraDenied = true
        }
    }

    private func configureAndRun() {
        if configured {
            resume()
            return
        }
        queue.async { [weak self] in
            guard let self = self else { return }
            self.session.beginConfiguration()
            if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
               let input = try? AVCaptureDeviceInput(device: dev),
               self.session.canAddInput(input) {
                self.session.addInput(input)
                self.device = dev
            }
            let output = AVCaptureMetadataOutput()
            if self.session.canAddOutput(output) {
                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
                let wanted: [AVMetadataObject.ObjectType] = [
                    .qr, .ean13, .ean8, .code128, .code39, .code93, .upce, .pdf417, .itf14, .aztec, .dataMatrix,
                ]
                let available = output.availableMetadataObjectTypes
                output.metadataObjectTypes = wanted.filter { available.contains($0) }
            }
            self.session.commitConfiguration()
            self.configured = true
            DispatchQueue.main.async {
                self.torchAvailable = (self.device?.hasTorch ?? false)
            }
            self.session.startRunning()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func resume() {
        paused = false
    }

    func toggleTorch() {
        guard let dev = device, dev.hasTorch else { return }
        do {
            try dev.lockForConfiguration()
            if dev.torchMode == .on {
                dev.torchMode = .off
                torchOn = false
            } else {
                try dev.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
                torchOn = true
            }
            dev.unlockForConfiguration()
        } catch {
            // 忽略手电筒切换失败
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !paused else { return }
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue,
              !value.isEmpty else { return }
        let now = Date()
        if value == lastValue && now.timeIntervalSince(lastAt) < 1.5 { return }
        lastValue = value
        lastAt = now
        paused = true
        onCode?(value)
    }
}

struct QRScannerView: UIViewRepresentable {
    let engine: ScannerEngine

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = engine.session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

struct ScanView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.presentationMode) var presentationMode
    @StateObject private var engine = ScannerEngine()
    @State private var statusText: String = "对准包裹条码或二维码"
    @State private var manual: String = ""
    @State private var handling = false
    @State private var finished = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            QRScannerView(engine: engine).ignoresSafeArea()
            VStack {
                HStack {
                    Button(action: { presentationMode.wrappedValue.dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white)
                            .padding(11)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    Spacer()
                    Text("扫码取货")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { engine.toggleTorch() }) {
                        Image(systemName: engine.torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(engine.torchOn ? .brandAccent : .white)
                            .padding(11)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    .opacity(engine.torchAvailable ? 1.0 : 0.35)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.brandAccent, lineWidth: 3)
                    .frame(width: 250, height: 170)

                Text("请将条码 / 二维码置于框内，光线不足可点右上角手电筒")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))
                    .padding(.top, 14)

                Spacer()

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if handling || finished {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .brandAccent))
                        }
                        Text(statusText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                    }
                    if engine.cameraDenied {
                        Text("相机权限未开启：请到系统设置允许相机访问，或在下方手动输入条码。")
                            .font(.system(size: 12))
                            .foregroundColor(.textSub)
                            .multilineTextAlignment(.center)
                    }
                    HStack(spacing: 8) {
                        TextField("手动输入条码/订单号", text: $manual)
                            .font(.system(size: 15))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x0B121B)))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cardLine, lineWidth: 1))
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                        Button(action: { submit(manual) }) {
                            Text("取货")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.brandAccent))
                        }
                        .disabled(manual.isEmpty || handling || finished)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.cardBg.opacity(0.96)))
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        }
        .onAppear {
            engine.onCode = { code in
                submit(code)
            }
            engine.start()
        }
        .onDisappear {
            engine.stop()
        }
    }

    private func submit(_ code: String) {
        if handling || finished { return }
        handling = true
        statusText = "正在取货…"
        Task { @MainActor in
            let r = await model.pickupByCode(code)
            handling = false
            if r.0 {
                finished = true
                statusText = "取货成功：\(r.1)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    presentationMode.wrappedValue.dismiss()
                }
            } else {
                statusText = r.1
                engine.resume()
            }
        }
    }
}