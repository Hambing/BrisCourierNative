import SwiftUI
import AVFoundation

/// D5 到货通话录音列表 + 播放
struct ArrivalRecListView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var items: [[String: Any]] = []
    @State private var loading = true
    @State private var errorMsg = ""
    @State private var playingId = ""
    @State private var loadingId = ""
    @State private var player: AVAudioPlayer? = nil

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(tr("到货通话录音", "到貨通話錄音", "Arrival call recordings"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("关闭", "關閉", "Close")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !errorMsg.isEmpty { BannerView(text: errorMsg, color: p.red) }
                        if loading {
                            HStack(spacing: 8) {
                                ProgressView().tint(p.accent)
                                Text(tr("正在加载…", "正在載入…", "Loading…")).font(.system(size: 13)).foregroundColor(p.sub)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                        } else if items.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "recordingtape").font(.system(size: 34)).foregroundColor(p.sub)
                                Text(tr("暂无到货通话录音", "暫無到貨通話錄音", "No arrival call recordings"))
                                    .font(.system(size: 14))
                                    .foregroundColor(p.sub)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                        } else {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, s in
                                row(s)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
        }
        .onAppear {
            Task { await load() }
        }
        .onDisappear {
            player?.stop()
            player = nil
        }
    }

    private func row(_ s: [String: Any]) -> some View {
        let p = model.p
        let id = jStr(s["id"])
        let name = jStr(s["customerName"])
        let stopIndex = jInt(s["stopIndex"])
        let resultAt = jStr(s["resultAt"])
        let dur = jInt(s["recordingDuration"])
        let isPlaying = playingId == id
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if stopIndex > 0 {
                        Pill(text: tr("第 \(stopIndex) 站", "第 \(stopIndex) 站", "Stop \(stopIndex)"), color: p.blue)
                    }
                    Text(name.isEmpty ? tr("客户", "客戶", "Customer") : name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.text)
                }
                HStack(spacing: 8) {
                    if !resultAt.isEmpty {
                        Text(shortTime(resultAt)).font(.system(size: 11)).foregroundColor(p.sub)
                    }
                    if dur > 0 {
                        Text(tr("时长 \(dur) 秒", "時長 \(dur) 秒", "\(dur)s")).font(.system(size: 11)).foregroundColor(p.sub)
                    }
                }
            }
            Spacer()
            Button {
                Task { await togglePlay(id: id) }
            } label: {
                if loadingId == id {
                    ProgressView().tint(p.accent).frame(width: 64)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        Text(isPlaying ? tr("停止", "停止", "Stop") : tr("播放", "播放", "Play"))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isPlaying ? p.red : p.blue))
                }
            }
            .buttonStyle(.plain)
        }
        .card(p)
    }

    private func load() async {
        loading = true
        errorMsg = ""
        items = await model.loadArrivalRecordings()
        loading = false
    }

    private func togglePlay(id: String) async {
        errorMsg = ""
        if playingId == id {
            player?.stop()
            player = nil
            playingId = ""
            return
        }
        player?.stop()
        player = nil
        playingId = ""
        if id.isEmpty { return }
        loadingId = id
        defer { loadingId = "" }
        let b64 = await model.loadArrivalRecordingBase64(id: id)
        guard let s = b64, let data = decodeBase64(s), !data.isEmpty else {
            errorMsg = tr("录音加载失败，请稍后重试", "錄音載入失敗，請稍後重試", "Failed to load recording. Try again later.")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let pl = try AVAudioPlayer(data: data)
            pl.prepareToPlay()
            pl.play()
            self.player = pl
            playingId = id
        } catch {
            errorMsg = tr("录音播放失败：\(error.localizedDescription)", "錄音播放失敗：\(error.localizedDescription)", "Playback failed: \(error.localizedDescription)")
        }
    }

    private func decodeBase64(_ s: String) -> Data? {
        if let r = s.range(of: "base64,") {
            return Data(base64Encoded: String(s[r.upperBound...]), options: .ignoreUnknownCharacters)
        }
        return Data(base64Encoded: s, options: .ignoreUnknownCharacters)
    }
}
