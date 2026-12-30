import SwiftUI
import Shared

struct SiteSelectView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("BRIS 脚夫")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                Text("请选择要连接的站点")
                    .font(.system(size: 14))
                    .foregroundColor(.textSub)
            }
            .padding(.top, 28)

            if let b = model.banner {
                BannerView(text: b)
            }

            VStack(spacing: 12) {
                ForEach(model.sitesList, id: \.siteId) { s in
                    Button(action: { model.chooseSite(s) }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.label)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(s.baseUrl)
                                    .font(.system(size: 12))
                                    .foregroundColor(.textSub)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(.brandAccent)
                        }
                        .card()
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }

            Spacer()
            Text("版本 \(model.appVersion) · 原生版")
                .font(.system(size: 12))
                .foregroundColor(.textSub)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.horizontal, 20)
    }
}

extension AppModel {
    var sitesList: [SiteOption] {
        Sites.shared.all
    }
}