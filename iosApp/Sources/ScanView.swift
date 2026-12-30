import SwiftUI
import AVFoundation
import UIKit

// MARK: - 相机扫码引擎（QR + Code39，P0-11）

final class ScannerEngine: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "me.happin.briscourier.scanner")
    private var device: AVCaptureDevice?
    private var configured = false
    private var lastCode = ""
    private var lastAt = Date.distantPast
    var onCode: ((String) -> Void)?
    var onDenied: (() -> Void)?

    func start(onCode: @escaping (String) -> Void) {
        self.onCode = onCode
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            sessionQueue.async { [weak self] in self?.configureAndRun() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
                if ok { self?.sessionQueue.async { self?.configureAndRun() } }
                else { DispatchQueue.main.async { self?.onDenied?() } }
            }
        default:
            DispatchQueue.main.async { [weak self] in self?.onDenied?() }
        }
    }

    private func configureAndRun() {
        if !configured {
            session.beginConfiguration()
            if let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
                device = d
                if let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input) {
                    session.addInput(input)
                }
            }
            let out = AVCaptureMetadataOutput()
            if session.canAddOutput(out) {
                session.addOutput(out)
                out.setMetadataObjectsDelegate(self, queue: .main)
                // 二维码 + Code39 一维条码（与网页 BarcodeDetector formats 对齐）
                let wanted: [AVMetadataObject.ObjectType] = [.qr, .code39]
                out.metadataObjectTypes = wanted.filter { out.availableMetadataObjectTypes.contains($0) }
            }
            session.commitConfiguration()
            configured = true
        }
        if !session.isRunning { session.startRunning() }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            self.setTorchSync(false)
        }
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async { [weak self] in self?.setTorchSync(on) }
    }

    private func setTorchSync(_ on: Bool) {
        guard let d = device, d.hasTorch, d.isTorchAvailable else { return }
        if (try? d.lockForConfiguration()) != nil {
            d.torchMode = on ? .on : .off
            d.unlockForConfiguration()
        }
    }

    var hasTorch: Bool {
        guard let d = device else { return false }
        return d.hasTorch && d.isTorchAvailable
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let m = metadataObjects.first as? AVMetadataMachineReadableCodeObject, let s = m.stringValue, !s.isEmpty else { return }
        let now = Date()
        if s == lastCode && now.timeIntervalSince(lastAt) < 2.0 { return }
        lastCode = s
        lastAt = now
        onCode?(s)
    }
}

private final class ScanPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private struct ScannerPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> ScanPreviewView {
        let v = ScanPreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: ScanPreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }
}

// MARK: - 扫码页（P0-11 / P1-17 / P2-29）

struct ScanView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var engine = ScannerEngine()
    @AppStorage("bris_scan_voice") private var voiceOn = true
    @State private var torchOn = false
    @State private var denied = false
    @State private var manualCode = ""
    @State private var busy = false
    @State private var lastMessage = ""
    @State private var lastOk = false
    @State private var lastPair = ""
    @State private var lastSelfClaimed = false
    @State private var sessionCount = 0
    @State private var countedKeys = Set<String>()

    private var isSelfClaim: Bool { model.selfClaimEnabled }
    private var title: String { isSelfClaim ? tr("扫码接单", "掃碼接單", "Scan to claim") : tr("扫码取货", "掃碼取貨", "Scan to pick up") }

    var body: some View {
        let p = model.p
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                // 顶栏
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    if isSelfClaim {
                        Text(tr("自助接单", "自助接單", "Self-claim"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(p.accent))
                    }
                    Spacer()
                    Button {
                        torchOn.toggle()
                        engine.setTorch(torchOn)
                    } label: {
                        Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(torchOn ? p.accent : .white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 8)

                // 取景框
                ZStack {
                    if denied {
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill").font(.system(size: 34)).foregroundColor(.white.opacity(0.6))
                            Text(tr("未获得相机权限，请在系统设置中允许相机后重试", "未取得相機權限，請在系統設定中允許相機後重試", "Camera permission is required. Enable it in Settings."))
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.85))
                                .multilineTextAlignment(.center)
                            Button {
                                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                            } label: {
                                Text(tr("去设置", "去設定", "Open Settings"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 18).padding(.vertical, 9)
                                    .background(Capsule().fill(p.accent))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 30)
                    } else {
                        ScannerPreview(session: engine.session)
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.85), lineWidth: 3)
                            .frame(width: 250, height: 250)
                        if busy {
                            ProgressView().tint(.white).scaleEffect(1.3)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 360)
                .clipped()

                // 结果 + 控制区
                VStack(alignment: .leading, spacing: 12) {
                    if !lastMessage.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: lastOk ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(lastOk ? p.green : p.red)
                                .font(.system(size: 18))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lastMessage)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(lastOk ? p.green : p.red)
                                if !lastPair.isEmpty {
                                    Text(lastPair + (lastSelfClaimed ? tr("（自助接单）", "（自助接單）", " (self-claim)") : ""))
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(p.text)
                                }
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                    }

                    HStack(spacing: 8) {
                        Text(tr("本次已扫 \(sessionCount) 包", "本次已掃 \(sessionCount) 包", "\(sessionCount) package(s) this session"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()
                        Toggle(isOn: $voiceOn) {
                            Text(tr("语音播报", "語音播報", "Voice"))
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.85))
                        }
                        .labelsHidden()
                        .tint(p.accent)
                        Button {
                            let sample = isSelfClaim ? tr("扫码接单成功", "掃碼接單成功", "Claimed") : tr("取货成功", "取貨成功", "Picked up")
                            SpeechEngine.shared.speak(sample, force: true)
                        } label: {
                            Text(tr("试听", "試聽", "Test"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().fill(Color.white.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        TextField(tr("手动输入包裹号/订单号（PK/SO）", "手動輸入包裹號/訂單號（PK/SO）", "Enter package/order no (PK/SO)"), text: $manualCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 14))
                            .foregroundColor(p.text)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                        Button {
                            let c = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !c.isEmpty {
                                manualCode = ""
                                handle(c)
                            }
                        } label: {
                            Text(tr("确定", "確定", "OK"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.accent))
                        }
                        .buttonStyle(.plain)
                    }

                    Text(tr("将标签条码/二维码对准取景框即可自动识别；天黑时可开右上角手电筒。",
                            "將標籤條碼/QR Code 對準取景框即可自動識別；天黑時可開右上角手電筒。",
                            "Aim the label barcode/QR at the frame. Use the torch in low light."))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.08))
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            engine.onDenied = { denied = true }
            engine.start { code in
                handle(code)
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            engine.stop()
        }
    }

    // MARK: - 扫码结果处理

    private func handle(_ raw: String) {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if code.isEmpty || busy { return }
        busy = true
        Task {
            let r = await model.pickupByCode(code)
            await MainActor.run {
                busy = false
                applyResult(r, raw: code)
            }
        }
    }

    private func applyResult(_ r: ScanResultInfo, raw: String) {
        let d = r.data
        if r.ok {
            let pkgNo = jStr(d["packageNo"])
            let orderNo = jStr(d["orderNo"])
            let already = jBool(d["alreadyPicked"])
            let selfClaimed = jBool(d["selfClaimed"])
            let key = pkgNo.isEmpty ? raw : pkgNo
            if !countedKeys.contains(key) {
                countedKeys.insert(key)
                sessionCount += 1
            }
            lastOk = true
            lastSelfClaimed = selfClaimed && !already
            if !orderNo.isEmpty && !pkgNo.isEmpty {
                lastPair = "\(orderNo) → \(pkgNo)"
            } else if !pkgNo.isEmpty {
                lastPair = pkgNo
            } else {
                lastPair = ""
            }
            if already {
                lastMessage = tr("已取货，无需重复扫码", "已取貨，無需重複掃碼", "Already picked up — no need to scan again")
                SpeechEngine.shared.speak(lastMessage, force: true)
            } else {
                if selfClaimed {
                    lastMessage = tr("扫码接单成功", "掃碼接單成功", "Claimed")
                } else {
                    lastMessage = r.message.isEmpty ? tr("取货成功", "取貨成功", "Picked up") : r.message
                }
                SpeechEngine.shared.speak(lastMessage, force: true)
            }
            // P2-29 成功：先蜂鸣振动，再语音播报
            ScanFeedback.success()
        } else {
            lastOk = false
            lastSelfClaimed = false
            lastPair = ""
            lastMessage = scanErrorText(code: r.errorCode, detail: r.message)
            ScanFeedback.failure()
            SpeechEngine.shared.speak(lastMessage, force: true)
        }
    }

    private func scanErrorText(code: String, detail: String) -> String {
        switch code {
        case "PACKAGE_NOT_FOUND", "ORDER_NOT_FOUND":
            return tr("未找到该包裹，请确认扫的是包裹标签", "找不到該包裹，請確認掃的是包裹標籤", "Package not found. Check the label.")
        case "PACKAGE_NOT_TODAY":
            return tr("该包裹不属于今日任务", "該包裹不屬於今日任務", "This package is not for today")
        case "PACKAGE_PACKING":
            return tr("包裹还在打包中，暂不能取货", "包裹還在打包中，暫不能取貨", "Package is still being packed")
        case "PACKAGE_NOT_PICKABLE", "PACKAGE_ALREADY_PICKED", "ALREADY_PICKED":
            return tr("该包裹当前不可取货（可能已取货）", "該包裹目前不可取貨（可能已取貨）", "Package cannot be picked up now (maybe already picked)")
        case "PACKAGE_ALREADY_DELIVERED", "ORDER_ALREADY_DELIVERED":
            return tr("该包裹已送达", "該包裹已送達", "Package already delivered")
        case "PACKAGE_NOT_READY", "NOT_READY":
            return tr("该包裹尚未准备好，请稍后再试", "該包裹尚未準備好，請稍後再試", "Package is not ready yet")
        default:
            return detail.isEmpty ? tr("扫码失败，请重试", "掃碼失敗，請重試", "Scan failed. Try again.") : detail
        }
    }
}
