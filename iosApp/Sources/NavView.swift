import SwiftUI
import MapKit
import UIKit

struct StopPin: Identifiable {
    let id: String
    let index: Int
    let coordinate: CLLocationCoordinate2D
    let isCurrent: Bool
    let isDone: Bool
}

/// C3 导航页：地图 + 站点路线 + 当前站卡片 + 外部地图跳转 + 重新规划 + 到达/送达/暂缓 + 退出
struct NavView: View {
    @EnvironmentObject var model: AppModel
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093),
        span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
    )
    @State private var starting = false
    @State private var errorMsg = ""
    @State private var pickNos = Set<String>()
    @State private var pickInitialized = false
    @State private var deliverTarget: STaskCard? = nil
    @State private var undeliverTarget: STaskCard? = nil
    @State private var arriving = false

    private var p: AppPalette { model.p }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("导航", "導航", "Navigation"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(p.text)
                Spacer()
                if model.navActive, let pl = model.navPlan {
                    Text(tr("第 \(model.navIndex + 1)/\(pl.orderNos.count) 站", "第 \(model.navIndex + 1)/\(pl.orderNos.count) 站", "Stop \(model.navIndex + 1)/\(pl.orderNos.count)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(p.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !errorMsg.isEmpty {
                        BannerView(text: errorMsg, color: p.red) { errorMsg = "" }
                    }
                    if model.navActive { activeBody } else { startBody }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
        }
        .toastHost()
        .onAppear {
            model.locator.requestOnce()
            if !pickInitialized {
                pickInitialized = true
                loadDefaultPick()
            }
            if model.navActive { updateRegion() }
        }
        .sheet(item: $deliverTarget) { c in
            DeliverSheet(card: c, onDone: {
                model.advanceNav()
                updateRegion()
            }).environmentObject(model)
        }
        .sheet(item: $undeliverTarget) { c in
            UndeliverSheet(card: c, onDone: {
                model.advanceNav()
                updateRegion()
            }).environmentObject(model)
        }
    }

    // MARK: - 未导航：选择站点并开始

    private var navCandidates: [STaskCard] {
        let cards = model.cards.filter { c in
            if c.isHistoric || c.isFuture { return false }
            let lat = c.pkg?.stopLat ?? c.rep.destLat
            let lng = c.pkg?.stopLng ?? c.rep.destLng
            return lat != 0 || lng != 0
        }
        return cards
    }

    private func loadDefaultPick() {
        let avail = Set(navCandidates.map { $0.rep.orderNo })
        var sel = Set<String>()
        if let trip = model.bundle?.trip, trip.day == model.serverDate {
            sel = Set(trip.orderNos.filter { avail.contains($0) })
        }
        if sel.isEmpty {
            sel = Set(navCandidates.filter { !$0.members.allSatisfy { $0.isFinished } }.map { $0.rep.orderNo })
        }
        pickNos = sel
    }

    private var startBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("选择要导航的包裹（按路线页顺序规划）", "選擇要導航的包裹（按路線頁順序規劃）", "Choose packages to navigate"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                Text(tr("起点：当前定位（未授权时用仓库位置）；同包多单只停一站。", "起點：目前定位（未授權時用倉庫位置）；同包多單只停一站。", "Start: current location (or warehouse if not permitted). One stop per package."))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
            }
            .card(p)

            if navCandidates.isEmpty {
                Text(tr("没有可导航的包裹（缺少地址坐标或任务已清空）", "沒有可導航的包裹（缺少地址座標或任務已清空）", "No navigable packages (missing coordinates or no tasks)"))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(navCandidates) { c in
                        let no = c.rep.orderNo
                        let on = pickNos.contains(no)
                        Button {
                            if on { pickNos.remove(no) } else { pickNos.insert(no) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundColor(on ? p.accent : p.sub)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(title(c)).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                    let addr = (c.pkg?.stopAddress.isEmpty == false ? c.pkg?.stopAddress : c.rep.fullAddress) ?? ""
                                    Text(addr).font(.system(size: 11)).foregroundColor(p.sub).lineLimit(1)
                                }
                                Spacer()
                                if c.members.allSatisfy({ $0.isFinished }) {
                                    Pill(text: tr("已送达", "已送達", "Delivered"), color: p.green)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(p)

                Button {
                    Task { await startSelected() }
                } label: {
                    if starting {
                        ProgressView().tint(.white)
                    } else {
                        Text(tr("开始规划并导航（\(pickNos.count) 站）", "開始規劃並導航（\(pickNos.count) 站）", "Plan & navigate (\(pickNos.count) stops)"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: p.green, disabled: starting || pickNos.isEmpty))
                .disabled(starting || pickNos.isEmpty)
            }
        }
    }

    private func title(_ c: STaskCard) -> String {
        let base: String
        if let pk = c.pkg, !pk.packageNo.isEmpty {
            base = tr("包裹 \(pk.packageNo)", "包裹 \(pk.packageNo)", "Package \(pk.packageNo)")
        } else {
            base = tr("订单 \(c.rep.orderNo)", "訂單 \(c.rep.orderNo)", "Order \(c.rep.orderNo)")
        }
        return base + (c.rep.customerName.isEmpty ? "" : " · " + c.rep.customerName)
    }

    private func startSelected() async {
        errorMsg = ""
        if pickNos.isEmpty { return }
        starting = true
        defer { starting = false }
        let waveKey = model.bundle?.activeWaveKey ?? ""
        // 优先使用路线页保存的本趟顺序（task-order）
        let serverKeys = await model.fetchTaskOrder(waveKey: waveKey)
        var ordered: [String] = []
        for k in serverKeys where pickNos.contains(k) && !ordered.contains(k) { ordered.append(k) }
        let display = model.cards.map { $0.rep.orderNo }
        for k in display where pickNos.contains(k) && !ordered.contains(k) { ordered.append(k) }
        let r = await model.startNavigation(waveKey: waveKey, orderNos: ordered, keepOrder: false)
        if r.0 {
            updateRegion()
        } else {
            errorMsg = r.1
        }
    }

    // MARK: - 导航中

    private var pins: [StopPin] {
        guard let pl = model.navPlan else { return [] }
        var out: [StopPin] = []
        for (i, no) in pl.orderNos.enumerated() {
            guard let c = model.cards.first(where: { $0.rep.orderNo == no }) ?? model.cards.first(where: { $0.members.contains { $0.orderNo == no } }) else { continue }
            let lat = c.pkg?.stopLat ?? c.rep.destLat
            let lng = c.pkg?.stopLng ?? c.rep.destLng
            out.append(StopPin(
                id: no + "-\(i)",
                index: i,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                isCurrent: i == model.navIndex,
                isDone: c.members.allSatisfy { $0.isFinished }
            ))
        }
        return out
    }

    private var activeBody: some View {
        let plan = model.navPlan
        let pins = self.pins
        let current = model.navCurrentCard
        return VStack(alignment: .leading, spacing: 12) {
            // 地图 + 站点
            VStack(spacing: 0) {
                Map(coordinateRegion: $region, annotationItems: pins) { pin in
                    MapAnnotation(coordinate: pin.coordinate) {
                        ZStack {
                            Circle()
                                .fill(pin.isDone ? p.green : (pin.isCurrent ? p.accent : p.blue))
                                .frame(width: pin.isCurrent ? 34 : 26, height: pin.isCurrent ? 34 : 26)
                                .overlay(Circle().stroke(Color.white, lineWidth: pin.isCurrent ? 2.5 : 1.5))
                            Text("\(pin.index + 1)")
                                .font(.system(size: pin.isCurrent ? 14 : 12, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .frame(height: 250)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let pl = plan {
                HStack(spacing: 8) {
                    Text(model.navSummary.isEmpty ? tr("\(pl.orderNos.count) 站 · \(String(format: "%.1f", pl.km)) km", "\(pl.orderNos.count) 站 · \(String(format: "%.1f", pl.km)) km", "\(pl.orderNos.count) stops · \(String(format: "%.1f", pl.km)) km") : model.navSummary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.sub)
                    Spacer()
                }
            }

            if let c = current {
                currentCard(c)
            } else {
                Text(tr("当前站点数据缺失，可点击重新规划或退出导航。", "目前站點資料缺失，可點擊重新規劃或退出導航。", "Current stop data missing. Re-plan or exit."))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                    .card(p)
            }

            HStack(spacing: 8) {
                ActionBtn(title: tr("重新规划", "重新規劃", "Re-plan"), color: p.blue, filled: true) {
                    Task {
                        if pickNos.isEmpty { loadDefaultPick() }
                        if let pl = plan, !pl.orderNos.isEmpty {
                            // 以当前站及之后的未完成站点重新规划
                            let rest = Array(pl.orderNos[min(model.navIndex, pl.orderNos.count - 1)...])
                            pickNos = Set(rest)
                            let r = await model.startNavigation(waveKey: model.navWaveKey, orderNos: rest, keepOrder: false)
                            if r.0 { updateRegion() } else { errorMsg = r.1 }
                        } else {
                            let r = await model.replanNavigation()
                            _ = r
                        }
                    }
                }
                ActionBtn(title: tr("下一站", "下一站", "Next stop"), color: p.accent) {
                    model.advanceNav()
                    updateRegion()
                }
                ActionBtn(title: tr("退出导航", "退出導航", "Exit nav"), color: p.red) {
                    model.endNavigation()
                    errorMsg = ""
                }
            }

            // 站点列表
            if let pl = plan {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("站点顺序", "站點順序", "Stops"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.text)
                    ForEach(Array(pl.legs.enumerated()), id: \.offset) { idx, leg in
                        if let c = model.cardForOrderNo(leg.orderNo) {
                            let done = c.members.allSatisfy { $0.isFinished }
                            Button {
                                // 跳到该站：把该站及之后的站点重排导航
                                Task {
                                    let rest = Array(pl.orderNos[idx...])
                                    let r = await model.startNavigation(waveKey: model.navWaveKey, orderNos: rest, keepOrder: true)
                                    if r.0 { updateRegion() } else { errorMsg = r.1 }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(done ? p.green : (idx == model.navIndex ? p.accent : p.blue)))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(title(c)).font(.system(size: 13, weight: idx == model.navIndex ? .bold : .medium)).foregroundColor(done ? p.sub : p.text)
                                        Text(tr("\(String(format: "%.1f", leg.km)) km · 约 \(Int(leg.driveMin.rounded())) 分钟", "\(String(format: "%.1f", leg.km)) km · 約 \(Int(leg.driveMin.rounded())) 分鐘", "\(String(format: "%.1f", leg.km)) km · ~\(Int(leg.driveMin.rounded())) min"))
                                            .font(.system(size: 11))
                                            .foregroundColor(p.sub)
                                    }
                                    Spacer()
                                    if idx == model.navIndex {
                                        Pill(text: tr("当前", "目前", "Current"), color: p.accent)
                                    } else if done {
                                        Pill(text: tr("已送达", "已送達", "Done"), color: p.green)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .card(p)
            }
        }
    }

    private func currentCard(_ c: STaskCard) -> some View {
        let pk = c.pkg
        let rep = c.rep
        let addr = (pk?.stopAddress.isEmpty == false ? pk?.stopAddress : rep.fullAddress) ?? ""
        let lat = pk?.stopLat ?? rep.destLat
        let lng = pk?.stopLng ?? rep.destLng
        let done = c.members.allSatisfy { $0.isFinished }
        let canDeliver = pk?.canDeliver ?? c.members.contains { $0.isOut }
        let canArrive = pk?.canArrive ?? c.members.contains { $0.isOut }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title(c))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.text)
                Spacer()
                if done {
                    Pill(text: tr("已送达", "已送達", "Delivered"), color: p.green)
                } else if c.isPendingPickup {
                    Pill(text: tr("待取货", "待取貨", "To pick up"), color: p.accent)
                } else {
                    Pill(text: tr("配送中", "配送中", "Out for delivery"), color: p.blue)
                }
            }
            if c.members.count > 1 {
                Pill(text: tr("合并 \(c.members.count) 单，一次交付", "合併 \(c.members.count) 單，一次交付", "\(c.members.count) orders, one delivery"), color: p.blue)
            }
            Text(addr.isEmpty ? tr("（无地址）", "（無地址）", "(No address)") : addr)
                .font(.system(size: 14))
                .foregroundColor(p.text)
            HStack(spacing: 10) {
                if !rep.customerName.isEmpty {
                    Label(rep.customerName, systemImage: "person.fill").font(.system(size: 13)).foregroundColor(p.sub)
                }
                if !rep.phone.isEmpty {
                    Label(rep.phone, systemImage: "phone.fill").font(.system(size: 13)).foregroundColor(p.sub)
                }
            }
            if let pk = pk, pk.cashTotal > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "banknote.fill").foregroundColor(p.red)
                    Text(tr("现金合计 \(model.fmtMoney(pk.cashTotal, rep.currency))（\(pk.cashOrderCount) 单）", "現金合計 \(model.fmtMoney(pk.cashTotal, rep.currency))（\(pk.cashOrderCount) 單）", "Cash \(model.fmtMoney(pk.cashTotal, rep.currency)) (\(pk.cashOrderCount) order(s))"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(p.red)
                }
            }
            if !rep.note.isEmpty {
                Text(tr("客户备注：", "客戶備註：", "Note: ") + rep.note).font(.system(size: 12)).foregroundColor(p.accent)
            }
            if let pk = pk, pk.isDeferred {
                Text(tr("已暂缓，可再次配送", "已暫緩，可再次配送", "Deferred, can retry delivery")).font(.system(size: 12)).foregroundColor(p.accent)
            }

            HStack(spacing: 8) {
                ActionBtn(title: tr("Apple地图", "Apple地圖", "Apple Maps"), color: p.blue) {
                    openAppleMaps(lat: lat, lng: lng, address: addr)
                }
                ActionBtn(title: tr("Google地图", "Google地圖", "Google Maps"), color: p.green) {
                    openGoogleMaps(lat: lat, lng: lng, address: addr)
                }
            }

            if !done {
                HStack(spacing: 8) {
                    if canArrive {
                        ActionBtn(title: arriving ? tr("到达中…", "到達中…", "Arriving…") : tr("到达", "到達", "Arrived"), color: p.blue, disabled: arriving) {
                            Task { await arrive(c) }
                        }
                    }
                    if canDeliver {
                        ActionBtn(title: tr("送达", "送達", "Deliver"), color: p.green, filled: true) {
                            deliverTarget = c
                        }
                        ActionBtn(title: tr("暂缓", "暫緩", "Defer"), color: p.accent) {
                            undeliverTarget = c
                        }
                    } else if c.isPendingPickup {
                        ActionBtn(title: tr("取货", "取貨", "Pick up"), color: p.accent, filled: true) {
                            Task {
                                let r = await model.pickupCard(c)
                                if r.0 { model.flash(r.1) } else { model.fail(r.1) }
                            }
                        }
                    }
                }
            } else if let pl = model.navPlan, model.navIndex + 1 < pl.orderNos.count {
                ActionBtn(title: tr("已完成，前往下一站", "已完成，前往下一站", "Done, next stop"), color: p.green, filled: true) {
                    model.advanceNav()
                    updateRegion()
                }
            }
        }
        .card(p)
    }

    private func arrive(_ c: STaskCard) async {
        if arriving { return }
        arriving = true
        defer { arriving = false }
        let r = await model.arriveCard(c)
        if r.0 { model.flash(r.1) } else { model.fail(r.1) }
    }

    private func updateRegion() {
        var coords: [CLLocationCoordinate2D] = []
        if let pl = model.navPlan {
            for leg in pl.legs {
                if leg.lat != 0 || leg.lng != 0 {
                    coords.append(CLLocationCoordinate2D(latitude: leg.lat, longitude: leg.lng))
                }
            }
        }
        if model.hasLocationFix {
            coords.append(CLLocationCoordinate2D(latitude: model.myLat, longitude: model.myLng))
        }
        guard !coords.isEmpty else { return }
        let lats = coords.map { $0.latitude }
        let lngs = coords.map { $0.longitude }
        let minLat = lats.min() ?? 0
        let maxLat = lats.max() ?? 0
        let minLng = lngs.min() ?? 0
        let maxLng = lngs.max() ?? 0
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.02, (maxLat - minLat) * 1.5),
            longitudeDelta: max(0.02, (maxLng - minLng) * 1.5)
        )
        region = MKCoordinateRegion(center: center, span: span)
    }
}
