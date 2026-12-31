import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 路线页（P0-9 导航中锁单 / P1-13 起点策略 / P1-14 自动保存 / P1-15 手动排序与恢复默认 / P0-8 导航前置校验）
struct RouteView: View {
    @EnvironmentObject var model: AppModel
    @State private var waveKey: String = ""
    @State private var selected = Set<String>()
    @State private var manualMode = false
    @State private var localOrder: [String] = []
    @State private var plan: SRoutePlan? = nil
    @State private var busyPlan = false
    @State private var busyNav = false
    @State private var err = ""
    @State private var info = ""
    @State private var tripSaveTask: Task<Void, Never>? = nil
    @State private var loadedKey = ""
    @State private var dragId: String? = nil
    @State private var busySingle: String = ""
    @State private var previewKey = ""
    @State private var planKey = ""

    private var bundle: SBundle? { model.bundle }
    private var nav: NavController { model.nav }

    private var waves: [SWave] { bundle?.waves ?? [] }

    /// 当前波次的卡片（未按手动顺序）
    private var waveCardsRaw: [STaskCard] {
        let cards = model.cards.filter { !$0.isHistoric }
        guard let w = waves.first(where: { $0.key == waveKey }) else { return cards }
        let members = Set(w.memberOrderNos + w.repOrderNos)
        return cards.filter { c in
            members.contains(c.rep.orderNo) || c.members.contains { members.contains($0.orderNo) }
        }
    }

    private var waveCards: [STaskCard] {
        let raw = waveCardsRaw
        if manualMode && !localOrder.isEmpty {
            let pos = Dictionary(uniqueKeysWithValues: localOrder.enumerated().map { ($1, $0) })
            return raw.sorted { (pos[$0.id] ?? 9999) < (pos[$1.id] ?? 9999) }
        }
        return raw
    }

    private var selectedCards: [STaskCard] {
        waveCards.filter { selected.contains($0.id) }
    }

    private var unpickedSelected: [STaskCard] {
        selectedCards.filter { !$0.members.allSatisfy { $0.isPicked } }
    }

    private var waitingConfirmSelected: [STaskCard] {
        selectedCards.filter { ($0.pkg?.previewGroup == "deferred") && !($0.pkg?.isRedeliveryReady ?? false) }
    }

    var body: some View {
        let p = model.p
        VStack(spacing: 0) {
            HStack {
                Text(tr("路线", "路線", "Route"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(p.text)
                Spacer()
                if nav.active {
                    Pill(text: tr("导航中", "導航中", "Navigating"), color: p.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    waveChips
                    if nav.active {
                        lockedSection
                    } else {
                        normalSection
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
            .refreshable {
                await model.refreshBundle(silent: true)
                await loadWave(force: false)
            }
        }
        .toastHost()
        .onAppear {
            if waveKey.isEmpty { waveKey = bundle?.activeWaveKey ?? waves.first?.key ?? "" }
            Task { await loadWave(force: true) }
        }
        .onChange(of: waveKey) { _ in
            Task { await loadWave(force: true) }
        }
        .onDisappear {
            tripSaveTask?.cancel()
        }
    }

    // MARK: - 波次切换

    private func waveChipSub(_ w: SWave) -> String {
        let state = w.hasOut ? tr("配送中", "配送中", "Out") : (w.hasAssigned ? tr("待取货", "待取貨", "To pick") : (w.hasPacking ? tr("打包中", "打包中", "Packing") : tr("已结束", "已結束", "Done")))
        let cards = model.cards.filter { !$0.isHistoric && !$0.isFuture && (w.memberOrderNos + w.repOrderNos).contains($0.rep.orderNo) }
        let pending = cards.filter { $0.anyAssigned && !$0.anyPacking }.count
        if pending > 0 { return "\(state) · " + tr("待取 \(pending)", "待取 \(pending)", "\(pending) to pick") }
        return state
    }

    private var waveChips: some View {
        let p = model.p
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(waves, id: \.key) { w in
                    let active = waveKey == w.key
                    Button {
                        if !nav.active { waveKey = w.key }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.label)
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? .white : p.text)
                            Text(waveChipSub(w))
                                .font(.system(size: 10))
                                .foregroundColor(active ? .white.opacity(0.8) : p.sub)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(active ? p.blue : p.card))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(active ? Color.clear : p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(nav.active)
                }
            }
        }
    }

    // MARK: - 导航中锁定视图（P0-9）

    private var lockedSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundColor(p.accent)
                Text(tr("导航中 · 顺序已锁定", "導航中 · 順序已鎖定", "Navigating · order locked"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(p.accent.opacity(0.5), lineWidth: 1))

            if !nav.stopSummary.isEmpty {
                Text(nav.stopSummary).font(.system(size: 12)).foregroundColor(p.sub)
            }

            ForEach(Array(nav.stops.enumerated()), id: \.element.id) { i, s in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(i == nav.idx ? p.accent : (s.hold ? p.red.opacity(0.7) : (i < nav.idx || s.arrived ? p.sub : p.blue))))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name.isEmpty ? s.customerName : s.name)
                            .font(.system(size: 14, weight: i == nav.idx ? .bold : .medium))
                            .foregroundColor(p.text)
                        if !s.address.isEmpty {
                            Text(s.address).font(.system(size: 12)).foregroundColor(p.sub).lineLimit(2)
                        }
                        HStack(spacing: 6) {
                            if i == nav.idx { Pill(text: tr("当前站", "目前站", "Current"), color: p.accent) }
                            if isStopDelivered(s) { Pill(text: tr("已送达", "已送達", "Delivered"), color: p.green) }
                            else if s.arrived { Pill(text: tr("已到达", "已到達", "Arrived"), color: p.green) }
                            if s.hold { Pill(text: tr("已暂缓", "已暫緩", "Held"), color: p.red) }
                        }
                    }
                    Spacer()
                    if s.hold && s.orderNo != "home" {
                        Button {
                            Task { await nav.releaseHold(orderNo: s.orderNo) }
                        } label: {
                            Text(tr("恢复", "恢復", "Resume")).font(.system(size: 12, weight: .semibold)).foregroundColor(p.blue)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(i == nav.idx ? p.accent : p.line, lineWidth: i == nav.idx ? 1.5 : 1))
            }

            if let h = bundle?.home, !h.address.isEmpty {
                let added = nav.stops.contains { $0.orderNo == "home" }
                ActionBtn(title: added ? tr("已加入回家站点", "已加入回家站點", "Home stop added") : tr("回家", "回家", "Go home"), color: p.green, filled: true, disabled: added) {
                    Task {
                        let r = await nav.appendHome()
                        if r.0 { model.flash(r.1) } else { model.fail(r.1) }
                    }
                }
            }

            ActionBtn(title: tr("返回导航", "返回導航", "Back to navigation"), color: p.accent, filled: true) {
                model.activeTab = 2
            }
        }
    }

    private func isStopDelivered(_ s: SNavStop) -> Bool {
        if s.orderNo == "home" { return false }
        let nos = s.orderNos.isEmpty ? [s.orderNo] : s.orderNos
        let found = nos.compactMap { model.bundle?.order($0) }
        return !found.isEmpty && found.allSatisfy { $0.isFinished }
    }

    // MARK: - 常规路线视图

    private var normalSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 12) {
            if !err.isEmpty { BannerView(text: err, color: p.red) }
            if !info.isEmpty { BannerView(text: info, color: p.green) }
            if !unpickedSelected.isEmpty {
                BannerView(text: tr("本趟还有 \(unpickedSelected.count) 包未取货：可预览路线，取货后才能点击「开始导航」。", "本趟還有 \(unpickedSelected.count) 包未取貨：可預覽路線，取貨後才能點「開始導航」。", "\(unpickedSelected.count) package(s) not picked up: you can preview the route, but pick them up before starting navigation."), color: p.accent)
            }

            HStack(spacing: 8) {
                ActionBtn(title: tr("全选", "全選", "Select all"), color: p.blue) {
                    for c in waveCards { selected.insert(c.id) }
                    scheduleTripSave()
                }
                ActionBtn(title: tr("清空", "清空", "Clear"), color: p.sub) {
                    selected.removeAll()
                    scheduleTripSave()
                }
                if manualMode {
                    ActionBtn(title: tr("恢复默认排序", "恢復預設排序", "Reset order"), color: p.accent) {
                        Task { await resetDefaultOrder() }
                    }
                }
            }

            let cards = waveCards
            if cards.isEmpty {
                Text(tr("当前波次没有可规划的任务", "目前波次沒有可規劃的任務", "No tasks in this wave"))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { i, c in
                        routeCard(c, index: i, total: cards.count)
                    }
                }
            }

            if let pl = plan {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("路线预览", "路線預覽", "Route preview")).font(.system(size: 13, weight: .semibold)).foregroundColor(p.text)
                    let km = String(format: "%.1f", pl.km)
                    let mn = "\(Int(pl.minutes.rounded()))"
                    Text(tr("全程 \(km) km · 约 \(mn) 分钟 · \(pl.orderNos.count) 站", "全程 \(km) km · 約 \(mn) 分鐘 · \(pl.orderNos.count) 站", "\(km) km · ~\(mn) min · \(pl.orderNos.count) stops"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(p.blue)
                    ForEach(Array(pl.orderNos.enumerated()), id: \.offset) { idx, no in
                        Text("\(idx + 1). \(no)").font(.system(size: 12, design: .monospaced)).foregroundColor(p.sub)
                    }
                    if pl.longLeg {
                        Text(tr("有长距离站点，请注意时间安排", "有長距離站點，請注意時間安排", "A long leg exists; plan your time.")).font(.system(size: 11)).foregroundColor(p.accent)
                    }
                }
                .card(p)
            }

            HStack(spacing: 8) {
                ActionBtn(title: busyPlan ? tr("规划中…", "規劃中…", "Planning…") : tr("预览路线", "預覽路線", "Preview"), color: p.blue, disabled: busyPlan || selectedCards.isEmpty) {
                    Task { await previewPlan() }
                }
                ActionBtn(title: busyNav ? tr("进入中…", "進入中…", "Starting…") : tr("开始导航（\(selectedCards.count) 站）", "開始導航（\(selectedCards.count) 站）", "Start navigation (\(selectedCards.count))"), color: p.accent, filled: true, disabled: busyNav || busyPlan || selectedCards.isEmpty) {
                    Task { await startNav() }
                }
            }

            Text(tr("勾选后自动保存为本趟配送；手动调序后进入手动排序模式；取货完成后才可开始导航，需客服确认的暂缓单不参与导航。",
                    "勾選後自動儲存為本趟配送；手動調序後進入手動排序模式；取貨完成後才可開始導航，需客服確認的暫緩單不參與導航。",
                    "Selection is saved automatically. Reordering switches to manual order mode. Pick up all packages before navigating; deferred orders awaiting confirmation are excluded."))
                .font(.system(size: 11))
                .foregroundColor(p.sub)
        }
    }

    private func routeCard(_ c: STaskCard, index i: Int, total: Int) -> some View {
        let p = model.p
        let on = selected.contains(c.id)
        let picked = c.members.allSatisfy { $0.isPicked }
        let waiting = (c.pkg?.previewGroup == "deferred") && !(c.pkg?.isRedeliveryReady ?? false)
        let name = c.rep.customerName
        let addr = c.pkg?.stopAddress.isEmpty == false ? (c.pkg?.stopAddress ?? "") : c.rep.fullAddress
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    if on { selected.remove(c.id) } else { selected.insert(c.id) }
                    scheduleTripSave()
                } label: {
                    Image(systemName: on ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20))
                        .foregroundColor(on ? p.accent : p.sub)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(i + 1). \(name.isEmpty ? c.rep.orderNo : name)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(p.text)
                        if c.isFuture { Pill(text: tr("次日单", "次日單", "Next day"), color: p.blue) }
                        if c.isPendingPickup { Pill(text: tr("待取货", "待取貨", "To pick"), color: p.accent) }
                        if waiting { Pill(text: tr("待客服确认", "待客服確認", "Awaiting CS"), color: p.red) }
                        if c.rep.isRedeliveryReady { Pill(text: tr("可再次派送", "可再次派送", "Redelivery"), color: p.green) }
                    }
                    if !addr.isEmpty {
                        Text(addr).font(.system(size: 12)).foregroundColor(p.sub).lineLimit(2)
                    }
                    if let pk = c.pkg, pk.orderCount > 1 || c.members.count > 1 {
                        Text(tr("包裹 \(pk.packageNo) · 合并 \(max(pk.orderCount, c.members.count)) 单", "包裹 \(pk.packageNo) · 合併 \(max(pk.orderCount, c.members.count)) 單", "Package \(pk.packageNo) · \(max(pk.orderCount, c.members.count)) orders"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(p.sub)
                    }
                    if !picked && !c.isFuture {
                        Text(tr("未取货，取货后才能导航", "未取貨，取貨後才能導航", "Not picked up yet; pick up before navigating"))
                            .font(.system(size: 11))
                            .foregroundColor(p.red)
                    }
                }
                Spacer()
                // P1-15 手动调序（上移/下移）+ P1-22 长按拖拽
                VStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal").font(.system(size: 14)).foregroundColor(p.sub)
                    Button {
                        move(c, delta: -1)
                    } label: {
                        Image(systemName: "arrow.up.circle").font(.system(size: 20)).foregroundColor(i > 0 ? p.blue : p.line)
                    }
                    .buttonStyle(.plain)
                    .disabled(i == 0)
                    Button {
                        move(c, delta: 1)
                    } label: {
                        Image(systemName: "arrow.down.circle").font(.system(size: 20)).foregroundColor(i < total - 1 ? p.blue : p.line)
                    }
                    .buttonStyle(.plain)
                    .disabled(i >= total - 1)
                }
            }
            // P1-25 单站导航 / 地图入口
            HStack(spacing: 8) {
                ActionBtn(title: busySingle == c.id ? tr("打开中…", "開啟中…", "Opening…") : tr("导航", "導航", "Navigate"), color: waiting ? p.sub : p.accent, disabled: waiting || !busySingle.isEmpty) {
                    Task { await singleNav(c) }
                }
                ActionBtn(title: tr("地图", "地圖", "Map"), color: p.blue) {
                    openMap(c)
                }
                Spacer()
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(on ? p.accent : p.line, lineWidth: on ? 1.5 : 1))
        .onDrag {
            dragId = c.id
            RouteDragContext.shared.current = c.id
            return NSItemProvider(object: c.id as NSString)
        }
        .onDrop(of: [.text], delegate: RouteDropDelegate(targetId: c.id) { from, to in
            moveCardBefore(from, to)
        })
    }

    // MARK: - 数据加载 / 选择保存 / 排序

    private func loadWave(force: Bool) async {
        let key = waveKey
        if !force && loadedKey == key { return }
        loadedKey = key
        plan = nil
        err = ""
        info = ""
        let cards = waveCardsRaw
        // 1) 本趟勾选：优先 bundle.trip（同波次），否则默认全选未取货之外的所有卡
        var sel = Set<String>()
        if let trip = bundle?.trip, trip.waveKey == key, !trip.orderNos.isEmpty {
            let nos = Set(trip.orderNos)
            for c in cards where nos.contains(c.rep.orderNo) || c.members.contains(where: { nos.contains($0.orderNo) }) {
                sel.insert(c.id)
            }
        }
        if sel.isEmpty {
            for c in cards where !c.isFuture { sel.insert(c.id) }
        }
        selected = sel
        // 2) 已有 task-order → 进入手动排序
        let keys = await model.fetchTaskOrder(waveKey: key)
        if !keys.isEmpty {
            manualMode = true
            localOrder = mapOrderKeys(keys: keys, cards: cards)
        } else {
            manualMode = false
            localOrder = []
        }
    }

    private func mapOrderKeys(keys: [String], cards: [STaskCard]) -> [String] {
        var out: [String] = []
        for k in keys {
            if let c = cards.first(where: { $0.id == k }) {
                if !out.contains(c.id) { out.append(c.id) }
            } else if let c = cards.first(where: { $0.rep.orderNo == k || $0.members.contains(where: { $0.orderNo == k }) }) {
                if !out.contains(c.id) { out.append(c.id) }
            }
        }
        return out
    }

    private func scheduleTripSave() {
        tripSaveTask?.cancel()
        let key = waveKey
        let nos = selectedCards.map { c -> String in
            if let pk = c.pkg, !pk.primaryOrderNo.isEmpty { return pk.primaryOrderNo }
            return c.rep.orderNo
        }
        tripSaveTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            _ = await model.saveTripSelection(waveKey: key, orderNos: nos)
        }
    }

    private func move(_ c: STaskCard, delta: Int) {
        err = ""
        var ids = waveCards.map { $0.id }
        guard let from = ids.firstIndex(of: c.id) else { return }
        let to = from + delta
        if to < 0 || to >= ids.count { return }
        ids.swapAt(from, to)
        localOrder = ids
        manualMode = true
        let key = waveKey
        Task {
            let ok = await model.saveTaskOrder(waveKey: key, keys: ids)
            if !ok { err = tr("保存排序失败，请稍后重试", "儲存排序失敗，請稍後重試", "Failed to save order. Try again.") }
        }
    }

    /// 拖拽排序：把 fromId 移到 toId 位置
    private func moveCardBefore(_ fromId: String, _ toId: String) {
        guard fromId != toId else { return }
        var ids = waveCards.map { $0.id }
        guard let from = ids.firstIndex(of: fromId), let to = ids.firstIndex(of: toId) else { return }
        let moved = ids.remove(at: from)
        ids.insert(moved, at: min(to, ids.count))
        localOrder = ids
        manualMode = true
        dragId = nil
        let key = waveKey
        Task {
            let ok = await model.saveTaskOrder(waveKey: key, keys: ids)
            if !ok { err = tr("保存排序失败，请稍后重试", "儲存排序失敗，請稍後重試", "Failed to save order. Try again.") }
        }
    }

    private func singleNav(_ c: STaskCard) async {
        err = ""
        info = ""
        busySingle = c.id
        defer { busySingle = "" }
        let r = await nav.startSingle(card: c)
        if r.0 {
            model.activeTab = 2
        } else {
            err = r.1
        }
    }

    private func openMap(_ c: STaskCard) {
        var lat = 0.0, lng = 0.0
        if let pk = c.pkg, pk.stopLat != 0 || pk.stopLng != 0 {
            lat = pk.stopLat; lng = pk.stopLng
        } else {
            for m in c.members where m.destLat != 0 || m.destLng != 0 { lat = m.destLat; lng = m.destLng; break }
        }
        guard lat != 0 || lng != 0 else { model.fail(tr("该站点缺少地址坐标", "該站點缺少地址座標", "This stop has no coordinates")); return }
        if let url = URL(string: "http://maps.apple.com/?ll=\(lat),\(lng)&q=\(lat),\(lng)") {
            UIApplication.shared.open(url)
        }
    }

    private func resetDefaultOrder() async {
        err = ""
        info = ""
        let ok = await model.saveTaskOrder(waveKey: waveKey, keys: [])
        if ok {
            manualMode = false
            localOrder = []
            model.flash(tr("已恢复默认排序", "已恢復預設排序", "Default order restored"))
        } else {
            err = tr("恢复默认排序失败，请稍后重试", "恢復預設排序失敗，請稍後重試", "Failed to restore default order")
        }
    }

    // MARK: - 预览 / 开始导航

    private func routePoints(_ cards: [STaskCard]) -> [GeoCoordPoint] {
        var pts: [GeoCoordPoint] = []
        for c in cards {
            var lat = 0.0, lng = 0.0
            if let pk = c.pkg, pk.stopLat != 0 || pk.stopLng != 0 {
                lat = pk.stopLat; lng = pk.stopLng
            } else {
                for m in c.members where m.destLat != 0 || m.destLng != 0 {
                    lat = m.destLat; lng = m.destLng
                    break
                }
            }
            if lat == 0 && lng == 0 { continue }
            let no = (c.pkg?.primaryOrderNo.isEmpty == false) ? (c.pkg?.primaryOrderNo ?? c.rep.orderNo) : c.rep.orderNo
            pts.append(GeoCoordPoint(orderNo: no, lat: lat, lng: lng, group: c.pkg?.previewGroup ?? "normal"))
        }
        return pts
    }

    private func precheck() -> String {
        if selectedCards.isEmpty { return tr("请先勾选本趟要配送的站点", "請先勾選本趟要配送的站點", "Select stops for this trip first") }
        if !unpickedSelected.isEmpty {
            return tr("还有 \(unpickedSelected.count) 包未取货，取货后才能开始导航", "還有 \(unpickedSelected.count) 包未取貨，取貨後才能開始導航", "\(unpickedSelected.count) package(s) not picked up yet. Pick them up before navigating.")
        }
        if !waitingConfirmSelected.isEmpty {
            return tr("有 \(waitingConfirmSelected.count) 单等待客服确认，暂不能导航", "有 \(waitingConfirmSelected.count) 單等待客服確認，暫不能導航", "\(waitingConfirmSelected.count) order(s) awaiting dispatcher confirmation cannot be navigated yet.")
        }
        return ""
    }

    private func previewPlan() async {
        err = ""
        info = ""
        if selectedCards.isEmpty {
            err = tr("请先勾选要预览的站点", "請先勾選要預覽的站點", "Select stops to preview first")
            return
        }
        let pts = routePoints(selectedCards)
        if pts.isEmpty {
            err = tr("所选站点缺少地址坐标", "所選站點缺少地址座標", "Selected stops have no coordinates")
            return
        }
        await model.loadRulesIfNeeded()
        let fix = model.freshFix(maxAge: 900)
        if fix.lat == 0 && fix.lng == 0 {
            err = tr("缺少起点坐标（未定位且未配置仓库坐标）", "缺少起點座標（未定位且未設定倉庫座標）", "Missing start point (no GPS fix and no warehouse coordinates)")
            return
        }
        let pKey = "\(Int(fix.lat * 1000)),\(Int(fix.lng * 1000))|\(manualMode ? 1 : 0)|" + pts.map { "\($0.orderNo):\(Int($0.lat * 10000)),\(Int($0.lng * 10000))" }.joined(separator: ",")
        if let cached = plan, planKey == pKey {
            info = tr("已复用缓存的路线预览，共 \(cached.orderNos.count) 站", "已複用快取的路线預覽，共 \(cached.orderNos.count) 站", "Reused cached preview, \(cached.orderNos.count) stops")
            return
        }
        busyPlan = true
        defer { busyPlan = false }
        let r = await model.requestRoutePlan(startLat: fix.lat, startLng: fix.lng, points: pts, preserveOrder: manualMode, taskPreview: true)
        if let r = r {
            plan = r
            planKey = pKey
            info = tr("已按\(manualMode ? "手动" : "最优")顺序生成预览，共 \(r.orderNos.count) 站", "已按\(manualMode ? "手動" : "最優")順序生成預覽，共 \(r.orderNos.count) 站", "Preview ready (\(manualMode ? "manual" : "optimal") order), \(r.orderNos.count) stops")
            if r.truncated {
                info += tr("（部分站点超出上限未纳入）", "（部分站點超出上限未納入）", " (some stops truncated)")
            }
        } else {
            err = tr("路线规划失败，请稍后重试", "路線規劃失敗，請稍後重試", "Route planning failed. Try again later.")
        }
    }

    private func startNav() async {
        err = ""
        info = ""
        nav.blockers = []
        let pre = precheck()
        if !pre.isEmpty {
            err = pre
            return
        }
        busyNav = true
        defer { busyNav = false }
        // P0-04：先进入预览（导航页确认后再正式开始），不再直接建会话
        let r = await nav.prepare(waveKey: waveKey, cards: selectedCards, keepOrder: manualMode)
        if r.0 {
            model.activeTab = 2
        } else {
            err = r.1
        }
    }
}

private struct RouteDropDelegate: DropDelegate {
    let targetId: String
    let onMove: (String, String) -> Void
    func dropEntered(info: DropInfo) {
        onMove(dragIdentifier(), targetId)
    }
    private func dragIdentifier() -> String { RouteDragContext.shared.current ?? "" }
    func performDrop(info: DropInfo) -> Bool { RouteDragContext.shared.current = nil; return true }
}

final class RouteDragContext {
    static let shared = RouteDragContext()
    var current: String? = nil
}
