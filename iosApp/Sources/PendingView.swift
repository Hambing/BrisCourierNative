import SwiftUI
import Shared

struct PendingView: View {
    @EnvironmentObject var model: AppModel
    @State private var showGuestChange = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            Image(systemName: "person.crop.circle.badge.clock")
                .font(.system(size: 52))
                .foregroundColor(.brandAccent)

            Text("等待管理员授权")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)

            VStack(spacing: 6) {
                Text("花名")
                    .font(.system(size: 12))
                    .foregroundColor(.textSub)
                Text(model.riderName.isEmpty ? "-" : model.riderName)
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundColor(.brandAccent)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.cardBg))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cardLine, lineWidth: 1))
            .padding(.horizontal, 4)

            HStack(spacing: 8) {
                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .textSub))
                Text(statusLine)
                    .font(.system(size: 13))
                    .foregroundColor(.textSub)
            }

            if !model.pendingNote.isEmpty {
                Text(model.pendingNote)
                    .font(.system(size: 13))
                    .foregroundColor(.textSub)
                    .multilineTextAlignment(.center)
            }

            if let b = model.banner {
                BannerView(text: b)
            }

            Text("管理员批准后会自动进入任务页，请保持本页面开启。")
                .font(.system(size: 12))
                .foregroundColor(.textSub)
                .multilineTextAlignment(.center)

            Spacer()

            VStack(spacing: 10) {
                Button(action: {
                    Task { await model.checkPendingOnce() }
                }) {
                    Text("立即刷新状态")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(action: {
                    Task { await model.resetIdentity() }
                }) {
                    Text("更换花名 / 重新申请")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.bottom, 18)
        }
        .padding(.horizontal, 20)
        .onAppear {
            model.startPendingPoll()
        }
    }

    private var statusLine: String {
        switch model.pendingStatus {
        case "rejected", "denied": return "申请被拒绝，请重新选择花名"
        case "revoked", "expired": return "授权已失效，请重新申请"
        case "approved", "active", "issued": return "已批准，正在进入…"
        default: return "已提交，等待后台批准…"
        }
    }
}