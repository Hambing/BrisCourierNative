import SwiftUI
import Shared

struct SiteSelectView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let p = model.p
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("BRIS " + tr("脚夫端", "腳夫端", "Courier"))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(p.text)
                    Text(tr("请选择要连接的站点", "請選擇要連線的站點", "Choose the site to connect"))
                        .font(.system(size: 14))
                        .foregroundColor(p.sub)
                }
                .padding(.top, 28)

                if let b = model.banner {
                    BannerView(text: b, color: p.red) { model.banner = nil }
                }

                ForEach(Sites.shared.all, id: \.siteId) { s in
                    Button {
                        model.chooseSite(s)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.label)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(p.text)
                                Text(s.baseUrl)
                                    .font(.system(size: 12))
                                    .foregroundColor(p.sub)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(p.accent)
                        }
                        .card(p)
                    }
                    .buttonStyle(.plain)
                }

                Text(tr("版本 \(model.appVersion) · 原生版", "版本 \(model.appVersion) · 原生版", "Version \(model.appVersion) · Native"))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)
            }
            .padding(.horizontal, 20)
        }
    }
}
