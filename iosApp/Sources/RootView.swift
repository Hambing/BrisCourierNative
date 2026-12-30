import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            model.p.bg.ignoresSafeArea()
            switch model.phase {
            case .launching:
                VStack(spacing: 14) {
                    ProgressView().tint(model.p.accent)
                    Text(tr("正在启动…", "正在啟動…", "Starting…"))
                        .font(.system(size: 14))
                        .foregroundColor(model.p.sub)
                }
            case .siteSelect:
                SiteSelectView()
            case .urlAccess:
                UrlAccessView()
            case .login:
                LoginView()
            case .pending:
                PendingView()
            case .main:
                MainTabView()
            }
        }
        .onAppear { model.bootstrap() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                model.onAppActive()
            } else if phase == .background {
                model.onAppBackground()
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.activeSelfieName != nil },
            set: { if !$0 { model.activeSelfieName = nil } }
        )) {
            SelfieSheet(name: model.activeSelfieName ?? "")
                .environmentObject(model)
        }
        .alert(tr("是否退出登录？", "是否登出？", "Sign out?"), isPresented: $model.showTaskDonePrompt) {
            Button(tr("否，保留登录", "否，保留登入", "No, stay signed in")) { model.keepLoginAfterDone() }
            Button(tr("是，退出登录", "是，登出", "Yes, sign out"), role: .destructive) { model.logoutAfterDone() }
        } message: {
            Text(tr("本次任务已全部完成。是否退出登录？", "本次任務已全部完成。是否登出？", "All tasks are complete. Sign out now?"))
        }
    }
}
