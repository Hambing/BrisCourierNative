import SwiftUI

/// C2 路线页：波次选择 → 勾选本趟 → 服务端 route/plan → 按包裹站点列表 → 手动调序同步 task-order → 开始导航
struct RouteView: View {
    @EnvironmentObject var model: AppModel
    @State private var waveKey: String = ""
    @State private var selectedNos = Set<String>()
    @State private var orderedNos: [String] = []
    @State private var plan: SRoutePlan? = nil
    @State private var loading = false
    @State private var planning = false
    @State private var errorMsg: String = ""
    @State private var manualMode = false
    @State private var initialized = false
    @State private var deliverTarget: STaskCard? = nil
    @State private var undeliverTarget: STaskCard? = nil
    @State private var showHomePromptDismissed = false

    private var allCards: [STaskCard] { model.cards }

    private func cardsForWave(_ key: String) -> [STaskCard] {
        guard !key.isEmpty else { return allCards }
        if let w = model.bundle?.waves.first(where: { $0.key == key }) {
            let members = Set(w.memberOrderNos + w.repOrderNos)
            return allCards.filter { c in
                members.contains(c.rep.orderNo) || c.members.contains { members.contains($0.orderNo) }
            }
        }
        return allCards
    }

    private var availableCards: [STaskCard] {
        cardsForWave(waveKey).filter { !$0.isHistoric && !$0.isFuture }
    }

    private var blockedCards: [STaskCard] {
        cardsForWave(waveKey).filter { c in
            if c.isFuture || c.isHistoric { return true }
            let lat = c.pkg?.stopLat ?? c.rep.destLat
            let lng = c.pkg?.stopLng ?? c.rep.destLng
            if lat == 0 && lng == 0 { return true }
            return false
        }
    }

    private var deferredCards: [STaskCard] {
        allCards.filter { c in
            !c.members.allSatisfy { $0.isFinished } && (c.pkg?.isDeferred == true || c.members.contains { $0.isDeferred })
        }
    }

    private var displayOrder: [String] {
        if let pl = plan, !pl.orderNos.isEmpty { return pl.orderNos }
        return orderedNos.filter { selectedNos.contains($0) }
    }

    private func card(_ no: String) -> STaskCard? {
        allCards.first { $0.rep.orderNo == no }
    }

    var body: some View {
        let p = model.p
        VStack(spacing: 0) {
            HStack {
                Text(tr("路线", "路線", "Route"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(p.text)
                Spacer()
                if loading || planning {
                    HStack(spacing: 5) {
                        ProgressView().tint(p.accent).scaleEffect(0.8)
                        Text(tr("规划中…", "規劃中…", "Planning…")).font(.system(size: 12)).foregroundColor(p.sub)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !errorMsg.isEmpty {
                        BannerView(text: errorMsg, color: p.red) { errorMsg = "" }
                    }
                    waveChips
                    selectionCard
                    planCard
                    deferredCard
                    blockedCard
                    homePromptCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
            .refreshable {
                await reloadForWave(keepSelection: true)
            }
        }
        .toastHost()
        .onAppear {
            if !initialized {
                initialized = true
                Task {
                    waveKey = model.bundle?.activeWaveKey ?? ""
                    if waveKey.isEmpty { waveKey = model.bundle?.waves.first?.key ?? "" }
                    await reloadForWave(keepSelection: false)
                }
            }
        }
        .sheet(item: $deliverTarget) { c in
            DeliverSheet(card: c).environmentObject(model)
        }
        .sheet(item: $undeliverTarget) { c in
            UndeliverSheet(card: c).environmentObject(model)
        }
    }

    // MARK: - 波次 chips

    private var waveChips: some View {
        let p = model.p
        let waves = model.bundle?.waves ?? []
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(waves, id: \.key) { w in
                    let active = waveKey == w.key
                    Button {
                        waveKey = w.key
                        Task { await reloadForWave(keepSelection: false) }
                    } label: {
                        Text(w.label)
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? .white : p.sub)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? p.blue : p.card))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(active ? Color.clear : p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if waves.isEmpty {
                    Text(tr("暂无波次", "暫無波次", "No waves")).font(.system(size: 13)).foregroundColor(p.sub)
                }
            }
        }
    }

    // MARK: - 本趟勾选

    private var selectionCard: some View {
        let p = model.p
        let cards = availableCards
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("本趟勾选", "本趟勾選", "This run"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                Spacer()
                Text(tr("已选 \(selectedNos.count) / \(cards.count) 包", "已選 \(selectedNos.count) / \(cards.count) 包", "\(selectedNos.count) / \(cards.count) selected"))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
            }
            if cards.isEmpty {
                Text(tr("当前波次没有可导航的包裹", "目前波次沒有可導航的包裹", "No navigable packages in this wave"))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
            } else {
                HStack(spacing: 8) {
                    ActionBtn(title: tr("全选", "全選", "Select all"), color: p.blue) {
                        selectedNos = Set(cards.map { $0.rep.orderNo })
                        Task { await computePlan() }
                    }
                    ActionBtn(title: tr("清空", "清空", "Clear"), color: p.sub) {
                        selectedNos.removeAll()
                        plan = nil
                    }
                    ActionBtn(title: tr("保存本趟", "儲存本趟", "Save run"), color: p.green, filled: true) {
                        Task {
                            let ok = await model.saveTripSelection(waveKey: waveKey, orderNos: orderedNos.filter { selectedNos.contains($0) })
                            if ok { model.flash(tr("本趟已保存", "本趟已儲存", "Run saved")) } else { model.fail(tr("保存失败", "儲存失敗", "Save failed")) }
                        }
                    }
                }
                ForEach(cards) { c in
                    let no = c.rep.orderNo
                    let on = selectedNos.contains(no)
                    let done = c.members.allSatisfy { $0.isFinished }
                    Button {
                        if on { selectedNos.remove(no) } else { selectedNos.insert(no) }
                        Task { await computePlan() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: on ? "checkmark.square.fill" : "square")
                                .foregroundColor(on ? p.accent : p.sub)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(packageTitle(c))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(done ? p.sub : p.text)
                                if c.members.count > 1 {
                                    Text(tr("合并 \(c.members.count) 单", "合併 \(c.members.count) 單", "\(c.members.count) orders"))
                                        .font(.system(size: 11))
                                        .foregroundColor(p.sub)
                                }
                            }
                            Spacer()
                            if done {
                                Pill(text: tr("已送达", "已送達", "Delivered"), color: p.green)
                            } else if c.isPendingPickup {
                                Pill(text: tr("待取货", "待取貨", "To pick up"), color: p.accent)
                            }
                            if c.members.contains(where: { $0.isCash }) {
                                Pill(text: tr("现金", "現金", "Cash"), color: p.red)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(p)
    }

    private func packageTitle(_ c: STaskCard) -> String {
        if let pk = c.pkg, !pk.packageNo.isEmpty { return tr("包裹 \(pk.packageNo)", "包裹 \(pk.packageNo)", "Package \(pk.packageNo)") + (c.rep.customerName.isEmpty ? "" : " · " + c.rep.customerName) }
        return tr("订单 \(c.rep.orderNo)", "訂單 \(c.rep.orderNo)", "Order \(c.rep.orderNo)") + (c.rep.customerName.isEmpty ? "" : " · " + c.rep.customerName)
    }

    // MARK: - 路线规划结果

    private var planCard: some View {
        let p = model.p
        let order = displayOrder
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(manualMode ? tr("手动排序路线", "手動排序路線", "Manual route") : tr("今日最优路线", "今日最優路線", "Best route today"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                Spacer()
                if let pl = plan {
                    Text(tr("\(String(format: "%.1f", pl.km)) km · 约 \(Int(pl.minutes.rounded())) 分钟", "\(String(format: "%.1f", pl.km)) km · 約 \(Int(pl.minutes.rounded())) 分鐘", "\(String(format: "%.1f", pl.km)) km · ~\(Int(pl.minutes.rounded())) min"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.accent)
                }
            }
            if let pl = plan, pl.longLeg {
                BannerView(text: tr("⚠️ 本线路含长途路段，建议使用高速路线，实际耗时以导航为准。", "⚠️ 本線路含長途路段，建議使用高速路線，實際耗時以導航為準。", "⚠️ Route includes a long leg. Use the fastest route; actual time depends on navigation."), color: p.accent)
            }
            if order.isEmpty {
                Text(tr("勾选本趟包裹后自动规划路线", "勾選本趟包裹後自動規劃路線", "Select packages to plan the route"))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
            } else {
                HStack(spacing: 8) {
                    if let pl = plan, !pl.orderNos.isEmpty {
                        ActionBtn(title: tr("开始导航", "開始導航", "Start navigation"), color: p.green, filled: true) {
                            Task {
                                let r = await model.startNavigation(waveKey: waveKey, orderNos: pl.orderNos, keepOrder: manualMode)
                                if r.0 { model.activeTab = 2 } else { model.fail(r.1) }
                            }
                        }
                    }
                    ActionBtn(title: tr("重新规划", "重新規劃", "Re-plan"), color: p.blue) {
                        Task {
                            if order.count > 1 && manualMode {
                                manualMode = false
                            }
                            await computePlan()
                        }
                    }
                }
                ForEach(Array(order.enumerated()), id: \.offset) { idx, no in
                    if let c = card(no) {
                        let leg = plan?.legs.first { $0.orderNo == no }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(c.members.allSatisfy { $0.isFinished } ? p.green : p.accent))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(packageTitle(c))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(c.members.allSatisfy { $0.isFinished } ? p.sub : p.text)
                                    let addr = (c.pkg?.stopAddress.isEmpty == false ? c.pkg?.stopAddress : c.rep.fullAddress) ?? ""
                                    Text(addr).font(.system(size: 11)).foregroundColor(p.sub).lineLimit(2)
                                    if let lg = leg {
                                        Text(tr("路段 \(String(format: "%.1f", lg.km)) km · 约 \(Int(lg.driveMin.rounded())) 分钟", "路段 \(String(format: "%.1f", lg.km)) km · 約 \(Int(lg.driveMin.rounded())) 分鐘", "Leg \(String(format: "%.1f", lg.km)) km · ~\(Int(lg.driveMin.rounded())) min"))
                                            .font(.system(size: 11))
                                            .foregroundColor(p.blue)
                                    }
                                }
                                Spacer()
                                VStack(spacing: 4) {
                                    Button {
                                        move(idx, -1)
                                    } label: {
                                        Image(systemName: "arrow.up").font(.system(size: 12)).foregroundColor(idx == 0 ? p.sub.opacity(0.4) : p.blue).frame(width: 28, height: 22)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)
                                    Button {
                                        move(idx, 1)
                                    } label: {
                                        Image(systemName: "arrow.down").font(.system(size: 12)).foregroundColor(idx == order.count - 1 ? p.sub.opacity(0.4) : p.blue).frame(width: 28, height: 22)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == order.count - 1)
                                }
                            }
                            if !c.members.allSatisfy({ $0.isFinished }) {
                                HStack(spacing: 6) {
                                    ActionBtn(title: tr("到达", "到達", "Arrived"), color: p.blue) {
                                        Task {
                                            let r = await model.arriveCard(c)
                                            if r.0 { model.flash(r.1) } else { model.fail(r.1) }
                                        }
                                    }
                                    if c.pkg?.canDeliver ?? c.members.contains(where: { $0.isOut }) {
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
                                    ActionBtn(title: tr("导航", "導航", "Nav"), color: p.blue) {
                                        Task {
                                            let r = await model.startNavigation(waveKey: waveKey, orderNos: [no], keepOrder: true)
                                            if r.0 { model.activeTab = 2 } else { model.fail(r.1) }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.field))
                    }
                }
            }
        }
        .card(p)
    }

    // MARK: - 暂缓待处理

    private var deferredCard: some View {
        let p = model.p
        let list = deferredCards
        if list.isEmpty { return AnyView(EmptyView()) }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("暂缓待处理（\(list.count)）", "暫緩待處理（\(list.count)）", "Deferred (\(list.count))"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                ForEach(list) { c in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(packageTitle(c)).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                            let reason = c.rep.deferReason.isEmpty ? tr("已暂缓", "已暫緩", "Deferred") : c.rep.deferReason
                            Text(reason + (c.rep.deferredAt.isEmpty ? "" : " · " + shortTime(c.rep.deferredAt)))
                                .font(.system(size: 11))
                                .foregroundColor(p.accent)
                        }
                        Spacer()
                        ActionBtn(title: tr("送达", "送達", "Deliver"), color: p.green, filled: true) {
                            deliverTarget = c
                        }
                        .frame(width: 74)
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.field))
                }
            }
            .card(p)
        )
    }

    // MARK: - 不可导航 / 待客服处理

    private var blockedCard: some View {
        let p = model.p
        let list = blockedCards
        if list.isEmpty { return AnyView(EmptyView()) }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("暂不可导航（次日单 / 历史单 / 缺坐标）", "暫不可導航（次日單 / 歷史單 / 缺座標）", "Not navigable (future / historic / no coordinates)"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.sub)
                ForEach(list.prefix(8)) { c in
                    HStack(spacing: 6) {
                        Text(packageTitle(c)).font(.system(size: 12)).foregroundColor(p.sub)
                        Spacer()
                        if c.isFuture { Pill(text: tr("次日单", "次日單", "Future"), color: p.sub) }
                        if c.isHistoric { Pill(text: tr("历史单", "歷史單", "Historic"), color: p.sub) }
                        let lat = c.pkg?.stopLat ?? c.rep.destLat
                        let lng = c.pkg?.stopLng ?? c.rep.destLng
                        if lat == 0 && lng == 0 && !c.isFuture && !c.isHistoric {
                            Pill(text: tr("缺坐标", "缺座標", "No coords"), color: p.red)
                        }
                    }
                }
            }
            .card(p)
        )
    }

    // MARK: - D3 路线结束询问是否回家

    private var homePromptCard: some View {
        let p = model.p
        guard let h = model.bundle?.home, !h.address.isEmpty, !showHomePromptDismissed else { return AnyView(EmptyView()) }
        let waveCards = cardsForWave(waveKey).filter { !$0.isHistoric && !$0.isFuture }
        let allDone = !waveCards.isEmpty && waveCards.allSatisfy { $0.members.allSatisfy { $0.isFinished } }
        if !allDone { return AnyView(EmptyView()) }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("本趟路线已完成，是否回家？", "本趟路線已完成，是否回家？", "Route complete. Head home?"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                Text(h.address).font(.system(size: 12)).foregroundColor(p.sub)
                HStack(spacing: 8) {
                    ActionBtn(title: tr("Apple地图回家", "Apple地圖回家", "Apple Maps home"), color: p.green, filled: true) {
                        openAppleMaps(lat: h.lat, lng: h.lng, address: h.address)
                        showHomePromptDismissed = true
                    }
                    ActionBtn(title: tr("Google地图回家", "Google地圖回家", "Google Maps home"), color: p.blue, filled: true) {
                        openGoogleMaps(lat: h.lat, lng: h.lng, address: h.address)
                        showHomePromptDismissed = true
                    }
                    ActionBtn(title: tr("不用了", "不用了", "No"), color: p.sub) {
                        showHomePromptDismissed = true
                    }
                }
            }
            .card(p)
        )
    }

    // MARK: - 数据加载与规划

    private func reloadForWave(keepSelection: Bool) async {
        errorMsg = ""
        loading = true
        defer { loading = false }
        let avail = Set(availableCards.map { $0.rep.orderNo })
        let serverKeys = await model.fetchTaskOrder(waveKey: waveKey)
        if !keepSelection {
            var sel = Set<String>()
            if let trip = model.bundle?.trip, trip.day == model.serverDate, trip.waveKey == waveKey || trip.waveKey.isEmpty {
                sel = Set(trip.orderNos.filter { avail.contains($0) })
            }
            if sel.isEmpty {
                sel = Set((model.bundle?.runnableOrderNos ?? []).filter { avail.contains($0) })
            }
            if sel.isEmpty {
                sel = Set(availableCards.filter { !$0.members.allSatisfy { $0.isFinished } }.map { $0.rep.orderNo })
            }
            if sel.isEmpty { sel = avail }
            selectedNos = sel
        } else {
            selectedNos = selectedNos.intersection(avail)
        }
        var ord: [String] = []
        for k in serverKeys where avail.contains(k) && !ord.contains(k) { ord.append(k) }
        for no in availableCardsOrdered() where !ord.contains(no) { ord.append(no) }
        orderedNos = ord
        manualMode = false
        await computePlan()
    }

    private func availableCardsOrdered() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for c in availableCards {
            let no = c.rep.orderNo
            if seen.insert(no).inserted { out.append(no) }
        }
        return out
    }

    private func computePlan() async {
        planning = true
        defer { planning = false }
        errorMsg = ""
        let picks = orderedNos.filter { selectedNos.contains($0) }
        guard !picks.isEmpty else {
            plan = nil
            return
        }
        var pts: [GeoCoordPoint] = []
        for no in picks {
            guard let c = card(no) else { continue }
            let lat = c.pkg?.stopLat ?? c.rep.destLat
            let lng = c.pkg?.stopLng ?? c.rep.destLng
            if lat == 0 && lng == 0 { continue }
            pts.append(GeoCoordPoint(orderNo: no, lat: lat, lng: lng, group: c.pkg?.previewGroup ?? "normal"))
        }
        if pts.isEmpty {
            plan = nil
            errorMsg = tr("所选包裹缺少地址坐标，无法规划路线", "所選包裹缺少地址座標，無法規劃路線", "Selected packages have no coordinates")
            return
        }
        let startLat = model.hasLocationFix ? model.myLat : (model.bundle?.warehouseLat ?? 0)
        let startLng = model.hasLocationFix ? model.myLng : (model.bundle?.warehouseLng ?? 0)
        if model.bundle?.warehouseLat == 0 && !model.hasLocationFix {
            model.locator.requestOnce()
        }
        let result = await model.requestRoutePlan(startLat: startLat, startLng: startLng, points: pts, preserveOrder: manualMode, taskPreview: false)
        if let pl = result {
            plan = pl
        } else {
            plan = nil
            let msg = model.banner
            errorMsg = msg ?? tr("路线规划失败，请稍后重试", "路線規劃失敗，請稍後重試", "Route planning failed. Try again later.")
            model.banner = nil
        }
    }

    private func move(_ idx: Int, _ delta: Int) {
        var order = displayOrder
        let j = idx + delta
        if idx < 0 || idx >= order.count || j < 0 || j >= order.count { return }
        order.swapAt(idx, j)
        // 将新顺序写回 orderedNos（只保留当前本趟勾选）
        let picked = Set(order)
        var next = order
        for no in orderedNos where !picked.contains(no) { next.append(no) }
        orderedNos = next
        manualMode = true
        Task {
            let ok = await model.saveTaskOrder(waveKey: waveKey, keys: order)
            if !ok { errorMsg = model.banner ?? tr("保存排序失败", "儲存排序失敗", "Failed to save order"); model.banner = nil }
            await computePlan()
        }
    }
}
