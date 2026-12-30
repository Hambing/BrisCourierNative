import SwiftUI
import Shared

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Color.brandBg.ignoresSafeArea()
            switch model.phase {
            case .launching:
                LaunchingView()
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
        .onAppear {
            if model.phase == .launching {
                model.bootstrap()
            }
        }
    }
}

struct LaunchingView: View {
    var body: some View {
        VStack(spacing: 18) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .brandAccent))
                .scaleEffect(1.3)
            Text("正在进入…")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.textSub)
        }
    }
}