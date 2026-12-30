import SwiftUI
import Shared

struct MainTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: Int = 0

    var body: some View {
        TabView(selection: $tab) {
            TasksView()
                .tabItem {
                    Image(systemName: "shippingbox")
                    Text("任务")
                }
                .tag(0)

            NavPlaceholderView()
                .tabItem {
                    Image(systemName: "location")
                    Text("导航")
                }
                .tag(1)

            MeView()
                .tabItem {
                    Image(systemName: "person")
                    Text("我的")
                }
                .tag(2)
        }
        .accentColor(.brandAccent)
    }
}

struct NavPlaceholderView: View {
    var body: some View {
        ZStack {
            Color.brandBg.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "map")
                    .font(.system(size: 44))
                    .foregroundColor(.textSub)
                Text("路线导航")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                Text("导航引导数据已由服务端返回（guide），原生导航页将在下一阶段接入。")
                    .font(.system(size: 13))
                    .foregroundColor(.textSub)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
        }
    }
}