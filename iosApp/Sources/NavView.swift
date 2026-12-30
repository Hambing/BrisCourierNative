import SwiftUI
import UIKit

/// 导航页（2.3.0）：地图折线 + 转向引导 + 语音 + 偏航重算 + 到站通知 + 客户位置 + 交通事件 + 暂缓/回家 + 退出
struct NavView: View {
    @EnvironmentObject var model: AppModel
    @State private var deliverTarget: STaskCard? = nil
    @State private var undeliverTarget: STaskCard? = nil
    @State private var showExitConfirm = false
    @State private var busyArrive = false
    @State private var localMsg = ""

    private var nav: NavController { model.nav }

    var body: some View {
        let p = model.p
        if !nav.active {
            idleView(p)
        } else {
            ZStack(alignment: .top) {
                // 地图
                RouteMapView(
                    coords: nav.route?.coords ?? [],
                    pins: nav.mapPins,
                    courier: nav.courierPoint,
                    heading: nav.curHeading,
                    follow: nav.follow,
                    headingUp: nav.headingUp,
                    fitToken: nav.routeRev
                )
                .ignoresSafeArea(edges: .top)

                VStack(spacing: 8) {
                    if !nav.fullscreen {
                        topBar(p)
                    } else {
                        HStack {
                            Button {
                                nav.fullscreen = false
                            } label: {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 38, height: 38)
                                    .background(Circle().fill(Color.black.opacity(0.55)))
                            }
                            .buttonStyle(.plain)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                    }

                    guideCard(p)
                    if !nav.fullscreen {
                        statusRow(p)
                    }
                    Spacer()

                    if !nav.fullscreen {
                        bottomPanel(p)
                    } else {
                        HStack(spacing: 8) {
                            ActionBtn(title: tr("到达", "到達", "Arrived"), color: p.green, filled: true, disabled: busyArrive) {
                                Task { await doArrive() }
                            }
                            ActionBtn(title: tr("下一站", "下一站", "Next"), color: p.accent, filled: true) {
                                Task { await nav.advance() }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
    }

    // MARK: - 未导航

    private func idleView(_ p: AppPalette) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "location.north.line")
                .font(.system(size: 42))
                .foregroundColor(p.sub)
            Text(tr("当前没有进行中的导航", "目前沒有進行中的導航", "No active navigation"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(p.text)
            Text(tr("请到「路线」页勾选本趟站点并点击「开始导航」。导航中会显示路线、转向语音、到站通知、客户位置与交通事件。",
                    "請到「路線」頁勾選本趟站點並點擊「開始導航」。導航中會顯示路線、轉向語音、到站通知、客戶位置與交通事件。",
                    "Go to Route, select stops and tap Start navigation. Turn-by-turn voice, arrival notice, customer location and traffic will be shown."))
                .font(.system(size: 12))
                .foregroundColor(p.sub)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            ActionBtn(title: tr("去路线页", "去路線頁", "Go to Route"), color: p.accent, filled: true) {
                model.activeTab = 1
            }
            .frame(width: 180)
            if let err = Optional(nav.navError), !err.isEmpty {
                Text(err).font(.system(size: 12)).foregroundColor(p.red).padding(.horizontal, 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.bg.ignoresSafeArea())
    }

    // MARK: - 顶栏

    private func topBar(_ p: AppPalette) -> some View {
        HStack(spacing: 8) {
            Button {
                showExitConfirm = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(p.text)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(p.card))
                    .overlay(Circle().stroke(p.line, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(nav.stopSummary.isEmpty ? tr("导航中", "導航中", "Navigating") : nav.stopSummary)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.text)
                    .lineLimit(1)
                if let st = nav.currentStop {
                    Text(st.name.isEmpty ? st.customerName : st.name)
                        .font(.system(size: 11))
                        .foregroundColor(p.sub)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))

            Spacer()

            iconBtn(nav.follow ? "location.fill" : "location", active: nav.follow) {
                nav.follow.toggle()
            }
            iconBtn("arrow.up", active: nav.headingUp) {
                nav.headingUp.toggle()
                if nav.headingUp { nav.follow = true }
            }
            iconBtn("figure.walk", active: nav.walkMode) {
                nav.toggleWalkMode()
            }
            iconBtn("arrow.up.left.and.arrow.down.right", active: nav.fullscreen) {
                nav.fullscreen = true
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func iconBtn(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        let p = model.p
        return Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(active ? .white : p.text)
                .frame(width: 36, height: 36)
                .background(Circle().fill(active ? p.accent : p.card))
                .overlay(Circle().stroke(active ? Color.clear : p.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 转向引导卡

    private func guideCard(_ p: AppPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: turnIcon(nav.guideText))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(p.accent)
                    .frame(width: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nav.guideText.isEmpty ? tr("正在获取导航引导…", "正在取得導航引導…", "Getting guidance…") : nav.guideText)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(p.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    HStack(spacing: 8) {
                        if nav.guideDist > 0 {
                            Text(nav.guideDist >= 1000 ? String(format: "%.1f km", nav.guideDist / 1000) : "\(Int(nav.guideDist.rounded())) m")
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundColor(p.accent)
                        }
                        if nav.remainingDist > 0 {
                            Text(tr("剩余 \(String(format: "%.1f", nav.remainingDist / 1000)) km · \(Int(nav.remainingMin.rounded())) 分钟",
                                    "剩餘 \(String(format: "%.1f", nav.remainingDist / 1000)) km · \(Int(nav.remainingMin.rounded())) 分鐘",
                                    "\(String(format: "%.1f", nav.remainingDist / 1000)) km · \(Int(nav.remainingMin.rounded())) min left"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(p.sub)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            if nav.rerouting {
                HStack(spacing: 6) {
                    ProgressView().tint(p.accent).scaleEffect(0.8)
                    Text(tr("正在重新规划路线…", "正在重新規劃路線…", "Rerouting…"))
                        .font(.system(size: 12))
                        .foregroundColor(p.accent)
                }
            }
            if nav.offRoute && !nav.rerouting {
                Text(tr("已偏离路线，等待服务端确认后自动重新规划", "已偏離路線，等待服務端確認後自動重新規劃", "Off route. Will reroute once confirmed."))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.red)
            }
            if !nav.navError.isEmpty {
                Text(nav.navError).font(.system(size: 12)).foregroundColor(p.red)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.card.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(p.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 12)
    }

    private func turnIcon(_ text: String) -> String {
        let t = text.lowercased()
        if t.contains("utm") || text.contains("掉头") { return "arrow.uturn.down" }
        if text.contains("左转") || text.contains("左轉") || t.contains("left") {
            if text.contains("急") || t.contains("sharp") { return "arrow.turn.up.left" }
            if text.contains("稍") || t.contains("slight") { return "arrow.up.left" }
            return "arrow.turn.up.left"
        }
        if text.contains("右转") || text.contains("右轉") || t.contains("right") { return "arrow.turn.up.right" }
        if text.contains("环岛") || text.contains("圓環") || t.contains("roundabout") { return "arrow.triangle.turn.up.right.diamond" }
        if text.contains("到达") || text.contains("到達") || t.contains("arrive") { return "mappin.circle.fill" }
        if text.contains("出发") || text.contains("出發") || t.contains("depart") { return "location.north.fill" }
        return "arrow.up"
    }

    // MARK: - 状态行（客户位置 / 到站通知 / 交通 / 自动暂缓）

    private func statusRow(_ p: AppPalette) -> some View {
        VStack(spacing: 6) {
            if let a = nav.arrivalInfo {
                HStack(spacing: 8) {
                    Image(systemName: "phone.badge.waveform.fill").foregroundColor(p.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("到站通知：\(a.customerName)", "到站通知：\(a.customerName)", "Arrival notice: \(a.customerName)"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.text)
                        Text(a.text).font(.system(size: 11)).foregroundColor(p.sub).lineLimit(2)
                    }
                    Spacer()
                    Pill(text: a.status == "answered" ? tr("已接听", "已接聽", "Answered") : tr("通知中", "通知中", "Notifying"), color: a.status == "answered" ? p.green : p.accent)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.97)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
            }
            if let c = nav.customer {
                HStack(spacing: 8) {
                    Image(systemName: "person.fill.viewfinder").foregroundColor(p.blue)
                    Text(tr("客户位置共享中", "客戶位置共享中", "Customer sharing location") + (c.updatedAt.isEmpty ? "" : " · " + shortTime(c.updatedAt)))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        openGoogleMaps(lat: c.lat, lng: c.lng, address: "")
                    } label: {
                        Text(tr("地图", "地圖", "Maps")).font(.system(size: 12, weight: .semibold)).foregroundColor(p.blue)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.97)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
            }
            if nav.trafficOnRoute > 0 || !nav.trafficEvents.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(p.red)
                    Text(tr("路线附近交通事件 \(nav.trafficEvents.count) 个，其中 \(nav.trafficOnRoute) 个在路线上", "路線附近交通事件 \(nav.trafficEvents.count) 個，其中 \(nav.trafficOnRoute) 個在路線上", "\(nav.trafficEvents.count) traffic event(s) nearby, \(nav.trafficOnRoute) on route"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.text)
                    Spacer()
                    if nav.trafficOnRoute > 0 {
                        Button {
                            Task { await nav.avoidTrafficAndReplan() }
                        } label: {
                            Text(tr("避开拥堵重算", "避開壅塞重算", "Avoid & reroute")).font(.system(size: 12, weight: .semibold)).foregroundColor(p.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.97)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
            }
            if !nav.autoDeferredNote.isEmpty {
                Text(nav.autoDeferredNote)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(p.red)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.97)))
            }
        }
        .padding(.horizontal, 12)
    }

    // MARK: - 底部面板

    private func bottomPanel(_ p: AppPalette) -> some View {
        let st = nav.currentStop
        return VStack(alignment: .leading, spacing: 10) {
            if let st = st {
                HStack(alignment: .top, spacing: 8) {
                    Text("\(nav.idx + 1)/\(nav.stops.count)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(st.arrived ? p.green : p.blue))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(st.name.isEmpty ? st.customerName : st.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(p.text)
                            if st.arrived { Pill(text: tr("已到达", "已到達", "Arrived"), color: p.green) }
                            if nav.nearStop && !st.arrived { Pill(text: tr("已到附近", "已到附近", "Nearby"), color: p.accent) }
                            if st.hold { Pill(text: tr("已暂缓", "已暫緩", "Held"), color: p.red) }
                        }
                        if !st.address.isEmpty {
                            Text(st.address).font(.system(size: 12)).foregroundColor(p.sub).lineLimit(2)
                        }
                        if !st.packageNo.isEmpty || !st.orderNos.isEmpty {
                            Text(st.packageNo + (st.orderNos.count > 1 ? " · \(st.orderNos.count) 单合并" : ""))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(p.sub)
                        }
                    }
                    Spacer()
                }

                // 联系/外部地图
                let phone = st.phone.isEmpty ? (model.cardForOrderNo(st.orderNo)?.rep.phone ?? "") : st.phone
                HStack(spacing: 8) {
                    if !phone.isEmpty {
                        ActionBtn(title: tr("电话", "電話", "Call"), color: p.green) {
                            let cleaned = phone.filter { "+0123456789".contains($0) }
                            if let u = URL(string: "tel://\(cleaned)") { UIApplication.shared.open(u) }
                        }
                    }
                    ActionBtn(title: tr("复制地址", "複製地址", "Copy address"), color: p.blue) {
                        UIPasteboard.general.string = [st.customerName, phone, st.address].filter { !$0.isEmpty }.joined(separator: "\n")
                        model.flash(tr("已复制地址", "已複製地址", "Address copied"))
                    }
                    ActionBtn(title: tr("Apple 地图", "Apple 地圖", "Apple Maps"), color: p.blue) {
                        openAppleMaps(lat: st.lat, lng: st.lng, address: st.address)
                    }
                    ActionBtn(title: tr("Google 地图", "Google 地圖", "Google Maps"), color: p.blue) {
                        openGoogleMaps(lat: st.lat, lng: st.lng, address: st.address)
                    }
                }

                // 第一排操作
                HStack(spacing: 8) {
                    ActionBtn(title: busyArrive ? tr("提交中…", "提交中…", "Sending…") : tr("到达", "到達", "Arrived"), color: p.green, filled: true, disabled: busyArrive || st.arrived || st.orderNo == "home") {
                        Task { await doArrive() }
                    }
                    ActionBtn(title: tr("送到", "送到", "Deliver"), color: p.accent, filled: true, disabled: st.orderNo == "home") {
                        if let c = model.cardForOrderNo(st.orderNo) { deliverTarget = c } else { model.fail(tr("未找到该订单的最新数据，请刷新后重试", "找不到該訂單的最新資料，請重新整理後重試", "Order data not found. Refresh and retry.")) }
                    }
                    ActionBtn(title: tr("未送达", "未送達", "Undelivered"), color: p.red, disabled: st.orderNo == "home") {
                        if let c = model.cardForOrderNo(st.orderNo) { undeliverTarget = c } else { model.fail(tr("未找到该订单的最新数据，请刷新后重试", "找不到該訂單的最新資料，請重新整理後重試", "Order data not found. Refresh and retry.")) }
                    }
                }
                // 第二排操作
                HStack(spacing: 8) {
                    ActionBtn(title: tr("暂缓此站", "暫緩此站", "Hold stop"), color: p.red) {
                        Task { await nav.holdCurrent() }
                    }
                    ActionBtn(title: tr("下一站", "下一站", "Next stop"), color: p.accent, filled: true) {
                        Task { await nav.advance() }
                    }
                    ActionBtn(title: nav.rerouting ? tr("重算中…", "重算中…", "Rerouting…") : tr("重新规划", "重新規劃", "Reroute"), color: p.blue, disabled: nav.rerouting) {
                        Task { await nav.replan(auto: false) }
                    }
                }
                // 暂缓列表（可恢复）
                let held = nav.stops.filter { $0.hold && $0.orderNo != "home" }
                if !held.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("已暂缓站点（\(held.count)）", "已暫緩站點（\(held.count)）", "Held stops (\(held.count))"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.sub)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(held) { h in
                                    HStack(spacing: 6) {
                                        Text(h.name.isEmpty ? h.customerName : h.name).font(.system(size: 12, weight: .medium)).foregroundColor(p.text)
                                        Button {
                                            Task { await nav.releaseHold(orderNo: h.orderNo) }
                                        } label: {
                                            Text(tr("恢复", "恢復", "Resume")).font(.system(size: 12, weight: .semibold)).foregroundColor(p.blue)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 9).padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.field))
                                }
                            }
                        }
                    }
                }
            } else {
                Text(tr("当前位置没有待办站点", "目前位置沒有待辦站點", "No stop to handle right now"))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                ActionBtn(title: tr("退出导航", "退出導航", "Exit navigation"), color: p.red, filled: true) {
                    showExitConfirm = true
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(p.bg.opacity(0.97))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(p.line, lineWidth: 1))
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .sheet(item: $deliverTarget) { c in
            DeliverSheet(card: c).environmentObject(model)
        }
        .sheet(item: $undeliverTarget) { c in
            UndeliverSheet(card: c).environmentObject(model)
        }
        .alert(tr("退出导航？", "退出導航？", "Exit navigation?"), isPresented: $showExitConfirm) {
            Button(tr("退出导航", "退出導航", "Exit"), role: .destructive) {
                Task { await nav.exit(speak: true) }
            }
            Button(tr("继续导航", "繼續導航", "Keep navigating"), role: .cancel) {}
        } message: {
            Text(tr("退出后服务端导航会话将结束，之后可在路线页重新开始。", "退出後服務端導航工作階段將結束，之後可在路線頁重新開始。", "The server navigation session will end; you can restart from Route."))
        }
    }

    private func doArrive() async {
        if busyArrive { return }
        busyArrive = true
        defer { busyArrive = false }
        let r = await nav.markArrived()
        if r.0 { model.flash(r.1) } else { model.fail(r.1) }
    }
}
