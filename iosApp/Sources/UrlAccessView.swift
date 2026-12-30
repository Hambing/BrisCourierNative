import SwiftUI
import UIKit

struct UrlAccessView: View {
    @EnvironmentObject var model: AppModel

    private var stageTitle: String {
        if model.urlBlocked { return tr("暂时无法访问", "暫時無法存取", "Access restricted") }
        switch model.urlStage {
        case "challenge", "verify": return tr("安全校验中", "安全校驗中", "Verifying")
        case "pending": return tr("等待管理员授权", "等待管理員授權", "Waiting for approval")
        case "ip_pending": return tr("等待网络授权", "等待網路授權", "Waiting for network approval")
        case "allowed": return tr("已授权，正在进入", "已授權，正在進入", "Approved")
        default: return tr("正在连接", "正在連線", "Connecting")
        }
    }

    var body: some View {
        let p = model.p
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 12) {
                    if model.urlBlocked {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(p.red)
                    } else {
                        Image(systemName: model.urlStage == "pending" ? "clock.badge.checkmark" : "lock.shield")
                            .font(.system(size: 44))
                            .foregroundColor(p.accent)
                        ProgressView().tint(p.accent)
                    }
                    Text(stageTitle)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(p.text)
                }
                .padding(.top, 44)

                VStack(alignment: .leading, spacing: 10) {
                    Text(model.urlMessage.isEmpty ? tr("正在与站点建立安全连接…", "正在與站點建立安全連線…", "Connecting to site…") : model.urlMessage)
                        .font(.system(size: 14))
                        .foregroundColor(p.text)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if !model.urlCode.isEmpty && !model.urlBlocked {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("授权编号（请告知管理员）", "授權編號（請告知管理員）", "Reference code (send to admin)"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(p.sub)
                            Text(model.urlCode)
                                .font(.system(size: 28, weight: .bold, design: .monospaced))
                                .foregroundColor(p.accent)
                                .textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = model.urlCode
                                model.flash(tr("已复制授权编号", "已複製授權編號", "Code copied"))
                            } label: {
                                Text(tr("复制编号", "複製編號", "Copy code"))
                            }
                            .buttonStyle(SecondaryButtonStyle(bg: p.field, line: p.line, fg: p.blue, small: true))
                            .frame(width: 120)
                            Text(tr("管理员在后台放行后，本页会自动进入，无需手动操作。", "管理員在後台放行後，本頁會自動進入，無需手動操作。", "Once approved in the admin panel, this page continues automatically."))
                                .font(.system(size: 12))
                                .foregroundColor(p.sub)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.field))
                    }
                }
                .card(p)

                if let site = model.site {
                    Text(tr("站点：\(site.label)", "站點：\(site.label)", "Site: \(site.label)"))
                        .font(.system(size: 12))
                        .foregroundColor(p.sub)
                }

                VStack(spacing: 10) {
                    if model.urlBlocked {
                        Button {
                            model.startHandshake()
                        } label: {
                            Text(tr("重试", "重試", "Retry"))
                        }
                        .buttonStyle(PrimaryButtonStyle(color: p.accent))
                    }
                    Button {
                        model.backToSites()
                    } label: {
                        Text(tr("返回重选站点", "返回重選站點", "Change site"))
                    }
                    .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                }
            }
            .padding(.horizontal, 20)
        }
        .toastHost()
    }
}
