import SwiftUI

struct PendingView: View {
    @EnvironmentObject var model: AppModel
    @State private var refreshing = false

    var body: some View {
        let p = model.p
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Image(systemName: "hourglass.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(p.accent)
                    Text(tr("等待配单员核实", "等待配單員核實", "Waiting for dispatcher approval"))
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(p.text)
                    Text(model.riderName)
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundColor(p.accent)
                }
                .padding(.top, 36)

                if !model.pendingPageMessage.isEmpty {
                    BannerView(text: model.pendingPageMessage, color: p.red)
                }
                if let b = model.banner {
                    BannerView(text: b, color: p.red) { model.banner = nil }
                }

                VStack(alignment: .leading, spacing: 12) {
                    if let img = b64Image(model.pendingPhotoB64) {
                        HStack {
                            Spacer()
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 132, height: 160)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Spacer()
                        }
                    }

                    HStack(spacing: 8) {
                        Circle()
                            .fill(model.pendingStatus == "pending" ? p.accent : p.blue)
                            .frame(width: 8, height: 8)
                        Text(statusText)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(p.text)
                    }

                    if let exp = model.pendingExpiresAt {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let remain = max(0, Int(exp.timeIntervalSince(ctx.date)))
                            Text(remain > 0
                                 ? tr("等待审核剩余约 \(fmtRemain(remain))", "等待審核剩餘約 \(fmtRemain(remain))", "About \(fmtRemain(remain)) left")
                                 : tr("审核等待时间已到，正在确认状态…", "審核等待時間已到，正在確認狀態…", "Waiting time elapsed, checking status…"))
                                .font(.system(size: 13))
                                .foregroundColor(remain > 0 ? p.sub : p.accent)
                        }
                    }

                    if !model.pendingNote.isEmpty {
                        Text(model.pendingNote)
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                }
                .card(p)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(tr("配单员在后台批准后会自动进入任务页；请保持本页面，不要关闭应用。",
                        "配單員在後台批准後會自動進入任務頁；請保持本頁面，不要關閉應用。",
                        "Once approved, the app enters Tasks automatically. Keep this page open."))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)

                VStack(spacing: 10) {
                    Button {
                        Task {
                            refreshing = true
                            await model.checkPendingOnce()
                            refreshing = false
                        }
                    } label: {
                        if refreshing {
                            ProgressView().tint(.white)
                        } else {
                            Text(tr("刷新状态", "重新整理狀態", "Refresh status"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(color: p.accent, disabled: refreshing))
                    .disabled(refreshing)

                    Button {
                        model.returnToRoleSelect()
                    } label: {
                        Text(tr("返回重选", "返回重選", "Choose again"))
                    }
                    .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .toastHost()
        .onAppear {
            model.startPendingPoll()
            Task { await model.checkPendingOnce() }
        }
    }

    private var statusText: String {
        switch model.pendingStatus {
        case "approved", "active": return tr("已通过核实，正在进入…", "已通過核實，正在進入…", "Approved. Entering…")
        case "pending", "": return tr("仍在等待配单员核实，请稍候。", "仍在等待配單員核實，請稍候。", "Still waiting for dispatcher approval.")
        default: return model.pendingStatus
        }
    }

    private func fmtRemain(_ s: Int) -> String {
        let m = s / 60
        let sec = s % 60
        return String(format: "%d:%02d", m, sec)
    }
}
