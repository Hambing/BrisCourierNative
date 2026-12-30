import SwiftUI
import Shared

private enum ConfirmAction: Identifiable {
    case logout
    case reset

    var id: String {
        switch self {
        case .logout: return "logout"
        case .reset: return "reset"
        }
    }
}

struct MeView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirm: ConfirmAction? = nil

    var body: some View {
        ZStack {
            Color.brandBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("我的")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.top, 14)

                    if let b = model.banner {
                        BannerView(text: b)
                    }

                    VStack(spacing: 0) {
                        infoRow("花名", model.riderName.isEmpty ? "-" : model.riderName, .brandAccent)
                        divider
                        infoRow("站点", model.site.map { "\($0.label)" } ?? "-", .white)
                        divider
                        infoRow("站点地址", model.site?.baseUrl ?? "-", .textSub)
                        divider
                        infoRow("在线状态", model.dutyOn ? "在线" : "离线", model.dutyOn ? .brandGreen : .textSub)
                        divider
                        infoRow("固定账号", model.account.isEmpty ? "-" : model.account, .white)
                        divider
                        infoRow("设备标识", String(model.deviceToken.prefix(8)) + "…", .textSub)
                        divider
                        infoRow("本机 Cookie", "\(model.client.cookieCount) 字节", .textSub)
                        divider
                        infoRow("版本", "\(model.appVersion) 原生 iOS", .textSub)
                        divider
                        infoRow("任务数", "\(model.bundle?.orders.count ?? 0)", .white)
                    }
                    .card()

                    Button(action: {
                        Task { @MainActor in await model.refreshBundle() }
                    }) {
                        Text("刷新任务")
                    }
                    .buttonStyle(PrimaryButtonStyle(color: .brandBlue))
                    .disabled(model.busy)

                    Button(action: { confirm = .logout }) {
                        Text("退出当前花名")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button(action: { confirm = .reset }) {
                        Text("清除本机身份并重新申请授权")
                            .foregroundColor(.brandRed)
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button(action: {
                        model.backToSites()
                    }) {
                        Text("切换站点")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Text("切换站点会回到站点选择页；同一站点重新打开会复用本机授权与登录状态。")
                        .font(.system(size: 12))
                        .foregroundColor(.textSub)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .alert(item: $confirm) { action in
            switch action {
            case .logout:
                return Alert(
                    title: Text("退出当前花名"),
                    message: Text("退出后需要重新登录或重新申请花名授权。"),
                    primaryButton: .destructive(Text("退出")) {
                        Task { @MainActor in await model.logoutCourier() }
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            case .reset:
                return Alert(
                    title: Text("清除本机身份"),
                    message: Text("将清除本机网关与登录状态并重新申请花名授权，确定继续？"),
                    primaryButton: .destructive(Text("清除")) {
                        Task { @MainActor in await model.resetIdentity() }
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
        }
    }

    private var divider: some View {
        Divider().background(Color.cardLine)
    }

    private func infoRow(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(.textSub)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(color)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
    }
}