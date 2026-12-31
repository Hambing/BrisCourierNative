import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var showTestInfo = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $model.activeTab) {
                TasksView()
                    .tabItem { Label(tr("任务", "任務", "Tasks"), systemImage: "list.bullet.rectangle") }
                    .tag(0)
                RouteView()
                    .tabItem { Label(tr("路线", "路線", "Route"), systemImage: "map") }
                    .tag(1)
                NavView()
                    .tabItem { Label(tr("导航", "導航", "Nav"), systemImage: "location.north.line") }
                    .tag(2)
                MeView()
                    .tabItem { Label(tr("我的", "我的", "Me"), systemImage: "person.crop.circle") }
                    .tag(3)
            }
            .tint(model.p.accent)

            // D8 测试模式悬浮球
            if model.testMode || model.bundle?.isTestMode == true {
                Button {
                    showTestInfo = true
                } label: {
                    VStack(spacing: 1) {
                        Text("TEST")
                            .font(.system(size: 12, weight: .heavy))
                        Text(tr("测试模式", "測試模式", "Test")).font(.system(size: 8, weight: .semibold))
                        if model.bundle?.isTestMode == true {
                            Text(tr("仅测试", "僅測試", "only")).font(.system(size: 8))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(model.p.red))
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 14)
                .padding(.bottom, 72)
            }
        }
        .toastHost()
        .overlay(alignment: .top) {
            if let b = model.newOrderBanner {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill")
                    Text(b)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button {
                        model.newOrderBanner = nil
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(model.p.accent))
                .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.newOrderBanner)
        .alert(tr("测试模式", "測試模式", "Test mode"), isPresented: $showTestInfo) {
            Button(tr("知道了", "知道了", "OK"), role: .cancel) {}
        } message: {
            Text(tr("当前站点处于测试模式：页面数据仅用于测试联调，请勿当作正式派单处理；测试订单的交货与现金规则以服务端返回为准。",
                    "目前站點處於測試模式：頁面資料僅用於測試聯調，請勿當作正式派單處理。",
                    "This site is in test mode: data is for testing only and should not be treated as live orders."))
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            // 位置共享需要定位权限被重新授予时恢复
            if model.phase == .main { model.restoreLocationSharing() }
        }
    }
}
