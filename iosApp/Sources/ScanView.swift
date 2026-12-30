import SwiftUI
import AVFoundation
import UIKit

final class VoiceSpeaker {
    private let synth = AVSpeechSynthesizer()

    func speak(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        let u = AVSpeechUtterance(string: t)
        if AppLang.isEnglish {
            u.voice = AVSpeechSynthesisVoice(language: "en-US")
        } else if AppLang.isHant {
            u.voice = AVSpeechSynthesisVoice(language: "zh-TW")
        } else {
            u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        }
        u.rate = 0.52
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }
}

final class QRPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

/// B6 扫码取货：连续扫多包计数 + 语音播报 + 手电筒 + 手动输入 PK/SO
struct ScanView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var torchOn = false
    @State private var manualCode = ""
    @State private var busy = false
    @State private var lastMessage = ""
    @State private var lastOk = true
    @State private var count = 0
    @State private var history: [ScanLog] = []
    @State private var voiceOn: Bool = (UserDefaults.standard.object(forKey: "bris_scan_voice") as? Bool) ?? true
    @State private var speaker = VoiceSpeaker()
    @State private var cameraError = ""
    @State private var scannedCodes = Set<String>()

    struct ScanLog: Identifiable {
        let id: String
        let code: String
        let ok: Bool
        let message: String
        let at: Date
    }

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 10) {
                HStack {
                    Text(tr("扫码取货", "掃碼取貨", "Scan to pick up"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("关闭", "關閉", "Close")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                ZStack {
                    QRScannerView(torchOn: $torchOn, onCode: { code in
                        handleCode(code)
                    }, onError: { msg in
                        cameraError = msg
                    })
                    .frame(height: 270)
                    .background(Color.black)

                    if !cameraError.isEmpty {
                        Text(cameraError)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.6)))
                    }

                    if cameraError.isEmpty {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(model.p.accent, lineWidth: 2.5)
                            .frame(width: 190, height: 190)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 14)

                // 控件：手电筒 / 语音 / 试听
                HStack(spacing: 8) {
                    Button {
                        torchOn.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                            Text(torchOn ? tr("手电筒 开", "手電筒 開", "Torch on") : tr("手电筒 关", "手電筒 關", "Torch off"))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(torchOn ? .white : p.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(torchOn ? p.accent : p.card))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        voiceOn.toggle()
                        UserDefaults.standard.set(voiceOn, forKey: "bris_scan_voice")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            Text(voiceOn ? tr("语音 开", "語音 開", "Voice on") : tr("语音 关", "語音 關", "Voice off"))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(voiceOn ? .white : p.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(voiceOn ? p.green : p.card))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        speaker.speak(tr("扫码取货已开启，请扫描包裹二维码", "掃碼取貨已開啟，請掃描包裹二維碼", "Scan pickup is ready. Scan the package QR code."))
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.circle")
                            Text(tr("试听", "試聽", "Test"))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(p.text)
                        .frame(width: 78)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.card))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                // 最近结果
                if !lastMessage.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: lastOk ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundColor(lastOk ? p.green : p.red)
                        Text(lastMessage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(p.text)
                            .lineLimit(2)
                        Spacer()
                        if count > 0 {
                            Pill(text: tr("已扫 \(count) 包", "已掃 \(count) 包", "\(count) scanned"), color: p.green)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill((lastOk ? p.green : p.red).opacity(0.14)))
                    .padding(.horizontal, 14)
                }

                // 手动输入
                HStack(spacing: 8) {
                    TextField(tr("手动输入包裹号/订单号（PK/SO）", "手動輸入包裹號/訂單號（PK/SO）", "Enter package/order code (PK/SO)"), text: $manualCode)
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                        .font(.system(size: 14))
                        .foregroundColor(p.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.field))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                    Button {
                        let c = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                        if c.isEmpty { return }
                        handleCode(c)
                        manualCode = ""
                    } label: {
                        Text(tr("提交", "提交", "Submit"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                .padding(.horizontal, 14)

                // 最近扫码记录
                if !history.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(history.prefix(12)) { h in
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: h.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(h.ok ? p.green : p.red)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(h.code).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(p.sub)
                                        Text(h.message).font(.system(size: 12)).foregroundColor(p.text)
                                    }
                                    Spacer()
                                    Text(shortTimeHMS(h.at)).font(.system(size: 10)).foregroundColor(p.sub)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.card))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }
                } else {
                    Text(tr("支持包裹号二维码（PK…）与订单号二维码（SO…）；扫到后自动取货并语音播报。",
                            "支援包裹號二維碼（PK…）與訂單號二維碼（SO…）；掃到後自動取貨並語音播報。",
                            "Supports package (PK…) and order (SO…) QR codes. Picked up automatically with voice feedback."))
                        .font(.system(size: 12))
                        .foregroundColor(p.sub)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func shortTimeHMS(_ d: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: d)
    }

    private func handleCode(_ raw: String) {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty || busy { return }
        busy = true
        Task {
            let r = await model.pickupByCode(c)
            await MainActor.run {
                busy = false
                lastOk = r.ok
                var msg = r.message
                if r.ok {
                    if !scannedCodes.contains(c) {
                        scannedCodes.insert(c)
                        count += 1
                    }
                    if model.bundle?.selfClaimEnabled == true {
                        msg += " " + tr("（自助接单）", "（自助接單）", "(Self-claim)")
                    }
                }
                lastMessage = msg
                history.insert(ScanLog(id: UUID().uuidString, code: c, ok: r.ok, message: msg, at: Date()), at: 0)
                if history.count > 30 { history.removeLast(history.count - 30) }
                if voiceOn {
                    let say = r.ok ? msg : (tr("取货失败，", "取貨失敗，", "Pickup failed, ") + msg)
                    speaker.speak(say)
                }
            }
        }
    }
}

/// 相机二维码扫描视图（AVFoundation）
struct QRScannerView: UIViewRepresentable {
    @Binding var torchOn: Bool
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> QRPreviewView {
        let view = QRPreviewView()
        let session = AVCaptureSession()
        context.coordinator.session = session
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill

        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
            DispatchQueue.main.async {
                onError(tr("相机权限未开启，请到系统设置中允许使用相机。", "相機權限未開啟，請到系統設定中允許使用相機。", "Camera permission denied. Enable it in Settings."))
            }
            return view
        }

        guard let device = AVCaptureDevice.default(for: .video) else {
            DispatchQueue.main.async {
                onError(tr("当前设备没有可用相机，请使用下方手动输入。", "目前裝置沒有可用相機，請使用下方手動輸入。", "No camera available. Use manual input below."))
            }
            return view
        }
        context.coordinator.device = device
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            DispatchQueue.main.async {
                onError(tr("无法启动相机，请使用下方手动输入。", "無法啟動相機，請使用下方手動輸入。", "Cannot start camera. Use manual input below."))
            }
            return view
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(context.coordinator, queue: DispatchQueue.main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            if !session.isRunning { session.startRunning() }
        }
        return view
    }

    func updateUIView(_ uiView: QRPreviewView, context: Context) {
        context.coordinator.setTorch(torchOn)
    }

    static func dismantleUIView(_ uiView: QRPreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private let parent: QRScannerView
        var session: AVCaptureSession?
        var device: AVCaptureDevice?
        private var lastCode = ""
        private var lastAt = Date.distantPast

        init(_ parent: QRScannerView) {
            self.parent = parent
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let s = obj.stringValue, !s.isEmpty else { return }
            let now = Date()
            if s == lastCode && now.timeIntervalSince(lastAt) < 2.2 { return }
            lastCode = s
            lastAt = now
            parent.onCode(s)
        }

        func setTorch(_ on: Bool) {
            guard let d = device, d.hasTorch else { return }
            if d.torchMode == (on ? .on : .off) { return }
            do {
                try d.lockForConfiguration()
                d.torchMode = on ? .on : .off
                d.unlockForConfiguration()
            } catch {
                // 忽略
            }
        }

        func stop() {
            if let s = session, s.isRunning {
                DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
            }
            if let d = device, d.hasTorch, d.torchMode == .on {
                try? d.lockForConfiguration()
                d.torchMode = .off
                d.unlockForConfiguration()
            }
        }
    }
}
