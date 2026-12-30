import SwiftUI
import Shared
import UIKit

struct UrlAccessView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            if model.urlBlocked {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 46))
                    .foregroundColor(.brandRed)
            } else if model.urlStage == "challenge" {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 46))
                    .foregroundColor(.brandBlue)
                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .brandBlue))
            } else {
                Image(systemName: "lock.shield")
                    .font(.system(size: 46))
                    .foregroundColor(.brandAccent)
                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .brandAccent))
            }

            Text(titleText)
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(.white)

            Text(model.urlMessage.isEmpty ? "正在连接站点…" : model.urlMessage)
                .font(.system(size: 14))
                .foregroundColor(.textSub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 8)

            if !model.urlCode.isEmpty && !model.urlBlocked {
                VStack(spacing: 8) {
                    Text("授权编号（请告知管理员）")
                        .font(.system(size: 12))
                        .foregroundColor(.textSub)
                    Text(model.urlCode)
                        .font(.system(size: 26, weight: .heavy, design: .monospaced))
                        .foregroundColor(.brandAccent)
                        .textSelection(.enabled)
                    Button(action: {
                        UIPasteboard.general.string = model.urlCode
                    }) {
                        Text("复制编号")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.brandBlue)
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.cardBg))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cardLine, lineWidth: 1))
                .padding(.horizontal, 4)

                Text("管理员在后台放行后，本页会自动进入，无需手动操作。")
                    .font(.system(size: 12))
                    .foregroundColor(.textSub)
                    .multilineTextAlignment(.center)
            }

            if let site = model.site {
                Text("站点：\(site.label) · \(site.baseUrl)")
                    .font(.system(size: 11))
                    .foregroundColor(.textSub)
                    .padding(.top, 4)
            }

            Spacer()

            VStack(spacing: 10) {
                if model.urlBlocked {
                    Button(action: { model.startHandshake() }) {
                        Text("重试")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                Button(action: { model.backToSites() }) {
                    Text("返回重选站点")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.bottom, 18)
        }
        .padding(.horizontal, 20)
    }

    private var titleText: String {
        if model.urlBlocked { return "暂时无法访问" }
        switch model.urlStage {
        case "challenge": return "安全校验中"
        case "pending": return "等待管理员授权"
        case "ip_pending": return "等待网络授权"
        default: return "正在连接"
        }
    }
}