import SwiftUI
import UIKit

enum TaskFilter: String, CaseIterable {
    case todo, done, history, all

    var title: String {
        switch self {
        case .todo: return tr("待办", "待辦", "To do")
        case .done: return tr("已送达", "已送達", "Delivered")
        case .history: return tr("历史", "歷史", "History")
        case .all: return tr("全部", "全部", "All")
        }
    }
}

/// 小号操作按钮（任务卡片 / 路线 / 导航复用）
struct ActionBtn: View {
    let title: String
    let color: Color
    var filled: Bool = false
    var disabled: Bool = false
    let action: () -> Void
    @EnvironmentObject var model: AppModel

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(filled ? .white : color)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(filled ? color.opacity(disabled ? 0.45 : 1.0) : color.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(color.opacity(filled ? 0 : 0.5), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct TasksView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: TaskFilter = .all
    @State private var waveKey: String = ""
    @State private var selectedIds = Set<String>()
    @State private var pickConfirm: STaskCard? = nil
    @State private var deliverTarget: STaskCard? = nil
    @State private var undeliverTarget: STaskCard? = nil
    @State private var proofTarget: STaskCard? = nil
    @State private var showScanner = false
    @State private var batchBusy = false
    @State private var showPickupAllConfirm = false
    // P1-14 本趟配送勾选（防抖 150ms 自动保存）
    @State private var tripSel: Set<String> = []
    @State private var tripCacheKey: String = ""
    @State private var tripSaveWork: Task<Void, Never>? = nil

    private var tripWave: String {
        waveKey.isEmpty ? (model.bundle?.activeWaveKey ?? "") : waveKey
    }

    private var tripSyncKey: String {
        let t = model.bundle?.trip
        return "\(t?.waveKey ?? "")|\(t?.orderNos.joined(separator: ",") ?? "")"
    }

    private func syncTripFromBundle() {
        if tripCacheKey == tripSyncKey { return }
        tripCacheKey = tripSyncKey
        if let t = model.bundle?.trip, t.isSaved, t.waveKey == tripWave || (t.isSaved && tripWave.isEmpty) {
            tripSel = Set(t.orderNos)
        } else if let b = model.bundle, let w = b.waves.first(where: { $0.key == b.activeWaveKey }) {
            tripSel = Set(b.taskCards().filter { b.cardInWave($0, wave: w) && !$0.isFuture && !$0.isHistoric && !$0.allDone }.map { $0.rep.orderNo })
        } else {
            tripSel = []
        }
    }

    private func toggleTrip(_ card: STaskCard) {
        if model.nav.active {
            model.fail(tr("导航中，顺序与本趟清单已锁定", "導航中，順序與本趟清單已鎖定", "Locked while navigating"))
            return
        }
        var s = tripSel
        let no = card.rep.orderNo
        if s.contains(no) {
            s.remove(no)
            for m in card.members { s.remove(m.orderNo) }
        } else {
            s.insert(no)
        }
        tripSel = s
        tripSaveWork?.cancel()
        let wk = tripWave
        let snapshot = Array(s)
        tripSaveWork = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            let ok = await model.saveTripSelection(waveKey: wk, orderNos: snapshot)
            if !ok { await MainActor.run { model.fail(tr("保存本趟配送失败", "儲存本趟配送失敗", "Failed to save trip selection")) } }
        }
    }

    /// P1-20 按波次分组的任务卡（保持原有相对顺序）
    private var cardGroups: [(wave: String, cards: [STaskCard])] {
        var order: [String] = []
        var map: [String: [STaskCard]] = [:]
        for c in displayCards {
            let w = c.rep.waveLabel.isEmpty ? tr("未分波次", "未分波次", "No wave") : c.rep.waveLabel
            if map[w] == nil { order.append(w); map[w] = [] }
            map[w]?.append(c)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private func waveGroupState(_ cards: [STaskCard]) -> (String, Color) {
        let p = model.p
        if !cards.isEmpty && cards.allSatisfy({ $0.members.allSatisfy { $0.isFinished } }) {
            return (tr("已完成", "已完成", "Done"), p.green)
        }
        if cards.contains(where: { $0.members.contains { $0.isOut } }) {
            return (tr("配送中", "配送中", "Out for delivery"), p.blue)
        }
        return (tr("待取货", "待取貨", "To pick up"), p.accent)
    }

    private var displayCards: [STaskCard] {
        var list = model.cards
        if !waveKey.isEmpty, let w = model.bundle?.waves.first(where: { $0.key == waveKey }) {
            let members = Set(w.memberOrderNos + w.repOrderNos)
            list = list.filter { c in
                members.contains(c.rep.orderNo) || c.members.contains { members.contains($0.orderNo) }
            }
        }
        if model.taskPhotoFilterMissing {
            return list.filter { $0.pkg?.isNeedsFix == true }
        }
        switch filter {
        case .todo:
            list = list.filter { !$0.isHistoric && !$0.members.allSatisfy { $0.isFinished } }
        case .done:
            list = list.filter { !$0.isHistoric && $0.members.allSatisfy { $0.isFinished } }
        case .history:
            list = list.filter { $0.isHistoric }
        case .all:
            break
        }
        return list
    }

    private var pendingPickCards: [STaskCard] {
        displayCards.filter { $0.anyAssigned && !$0.isFuture && !$0.isHistoric }
    }

    private var activeWave: SWave? {
        let k = tripWave
        return model.bundle?.waves.first(where: { $0.key == k })
    }

    private var tripTotalPackages: Int {
        (model.bundle?.pendingPackageCount ?? 0) + (model.bundle?.pickedPackageCount ?? 0)
    }

    private var tripTotalOrders: Int {
        model.bundle?.taskCards().filter { !$0.isHistoric && !$0.isFuture }.reduce(0) { $0 + max($1.members.count, $1.pkg?.orderCount ?? 0) } ?? 0
    }

    private func tripTier() -> String {
        let seen = model.bundle?.taskCards().filter { !$0.isHistoric && !$0.isFuture }.compactMap { $0.rep.tier }.filter { !$0.isEmpty } ?? []
        if seen.contains("core") { return tr("3小时达", "3小時達", "3h delivery") }
        if seen.contains("sameday") { return tr("当日达", "當日達", "Same-day") }
        if seen.contains("far") { return tr("夜间班", "夜間班", "Night batch") }
        return ""
    }

    var body: some View {
        let p = model.p
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        DutyCard()
                        kpiRow
                        topHints
                        waveChips
                        filterBar
                        batchBar
                        if displayCards.isEmpty {
                            emptyView
                        } else {
                            if (model.bundle?.waves.isEmpty ?? true) && !displayCards.isEmpty {
                                Text(tr("波次信息同步中，请刷新", "波次資訊同步中，請重新整理", "Wave info syncing, please refresh"))
                                    .font(.system(size: 11)).foregroundColor(p.blue)
                            }
                            LazyVStack(spacing: 12) {
                                ForEach(Array(cardGroups.enumerated()), id: \.offset) { _, g in
                                    let st = waveGroupState(g.cards)
                                    HStack(spacing: 6) {
                                        Rectangle().fill(p.line).frame(height: 1)
                                        Text(g.wave).font(.system(size: 12, weight: .bold)).foregroundColor(p.text)
                                        Pill(text: st.0, color: st.1)
                                        Text(tr("\(g.cards.count) 包", "\(g.cards.count) 包", "\(g.cards.count) pkg")).font(.system(size: 11)).foregroundColor(p.sub)
                                        Rectangle().fill(p.line).frame(height: 1)
                                    }
                                    .padding(.top, 2)
                                    ForEach(g.cards) { card in
                                        let inSelWave = activeWave.map { model.bundle?.cardInWave(card, wave: $0) ?? false } ?? true
                                        TaskCardRow(
                                            card: card,
                                            selectable: card.anyAssigned && !card.isFuture && !card.isHistoric,
                                            isSelected: selectedIds.contains(card.id),
                                            showTripToggle: inSelWave && (card.anyAssigned || card.anyOut) && !card.isFuture && !card.isHistoric && !card.allDone,
                                            tripOn: tripSel.contains(card.rep.orderNo),
                                            onToggle: { toggleSelect(card) },
                                            onTrip: { toggleTrip(card) },
                                            onPickup: { onPickupTap(card) },
                                            onArrive: { onArriveTap(card) },
                                            onDeliver: { deliverTarget = card },
                                            onDefer: { undeliverTarget = card },
                                            onProof: { proofTarget = card },
                                            onNav: { singleNav(card) }
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 90)
                }
                .refreshable {
                    await model.refreshBundle(silent: false)
                }
            }

            // B6 扫码取货入口
            Button {
                showScanner = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "qrcode.viewfinder").font(.system(size: 18, weight: .semibold))
                    Text(model.selfClaimEnabled ? tr("扫码接单", "掃碼接單", "Scan") : tr("扫码取货", "掃碼取貨", "Scan"))
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 13)
                .background(Capsule().fill(p.accent))
                .shadow(color: .black.opacity(0.3), radius: 6, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 16)
            .padding(.bottom, 16)
        }
        .toastHost()
        .onAppear {
            syncTripFromBundle()
            Task { await model.refreshBundle(silent: true) }
        }
        .onChange(of: tripSyncKey) { _ in
            syncTripFromBundle()
        }
        .onChange(of: waveKey) { _ in
            tripCacheKey = ""
            syncTripFromBundle()
        }
        .onChange(of: model.taskPhotoFilterMissing) { on in
            if on { filter = .all }
        }
        .sheet(isPresented: $showScanner) {
            ScanView().environmentObject(model)
        }
        .sheet(item: $deliverTarget) { c in
            DeliverSheet(card: c).environmentObject(model)
        }
        .sheet(item: $undeliverTarget) { c in
            UndeliverSheet(card: c).environmentObject(model)
        }
        .sheet(item: $proofTarget) { c in
            ProofSheet(card: c).environmentObject(model)
        }
        .alert(item: $pickConfirm) { card in
            Alert(
                title: Text(tr("确认取货？", "確認取貨？", "Confirm pickup?")),
                message: Text(pickupConfirmText(card)),
                primaryButton: .default(Text(tr("取货", "取貨", "Pick up"))) {
                    Task { await runPickup(card) }
                },
                secondaryButton: .cancel(Text(tr("取消", "取消", "Cancel")))
            )
        }
        .alert(tr("一键取货", "一鍵取貨", "Pick up all"), isPresented: $showPickupAllConfirm) {
            Button(tr("确认取货", "確認取貨", "Pick up")) {
                Task {
                    batchBusy = true
                    let r = await model.pickupAll()
                    batchBusy = false
                    if r.0 { model.flash(r.1) } else { model.fail(r.1) }
                    selectedIds.removeAll()
                }
            }
            Button(tr("取消", "取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("将对待取货的 \(pendingPickCards.count) 个包裹逐一取货。", "將對待取貨的 \(pendingPickCards.count) 個包裹逐一取貨。", "Pick up all \(pendingPickCards.count) pending packages."))
        }
        .sheet(isPresented: $model.showDutyBlock) {
            DutyBlockView().environmentObject(model)
        }
    }

    // MARK: - 顶栏（B3）

    private var topBar: some View {
        let p = model.p
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("BRIS " + tr("脚夫端", "腳夫端", "Courier"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(p.text)
                HStack(spacing: 5) {
                    Text(model.riderName.isEmpty ? "—" : model.riderName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(p.accent)
                    Text("·").foregroundColor(p.sub)
                    syncText
                }
            }
            Spacer()
            Menu {
                ForEach(AppLang.options, id: \.id) { opt in
                    Button {
                        model.setLanguage(opt.id)
                    } label: {
                        Text(opt.label + (model.language == opt.id ? " ✓" : ""))
                    }
                }
            } label: {
                Image(systemName: "globe")
                    .font(.system(size: 15))
                    .foregroundColor(p.text)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.card))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
            }
            Button {
                Task { await model.refreshBundle(silent: false) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15))
                    .foregroundColor(p.text)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.card))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(p.bg)
    }

    private var syncText: some View {
        let p = model.p
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        switch model.sync {
        case .ok:
            let t = model.lastRefresh.map { df.string(from: $0) } ?? ""
            return AnyView(Text(tr("已同步 \(t)", "已同步 \(t)", "Synced \(t)")).font(.system(size: 11)).foregroundColor(p.sub))
        case .syncing:
            return AnyView(Text(tr("同步中…", "同步中…", "Syncing…")).font(.system(size: 11)).foregroundColor(p.blue))
        case .failed(let msg):
            return AnyView(Text(tr("同步失败：", "同步失敗：", "Sync failed: ") + msg).font(.system(size: 11)).foregroundColor(p.red).lineLimit(1))
        }
    }

    // MARK: - KPI / 波次 / 筛选 / 批量

    private var kpiRow: some View {
        let p = model.p
        let b = model.bundle
        return HStack(spacing: 8) {
            kpiBox(title: tr("待配送", "待配送", "To deliver"), value: "\(b?.pendingPackageCount ?? 0)", color: p.accent)
            kpiBox(title: tr("已取货", "已取貨", "Picked up"), value: "\(b?.pickedPackageCount ?? 0)", color: p.blue)
            Button {
                model.taskPhotoFilterMissing.toggle()
            } label: {
                VStack(spacing: 2) {
                    Text("\(b?.missingPhotoPackageCount ?? 0)")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor((b?.missingPhotoPackageCount ?? 0) > 0 ? p.red : p.sub)
                    Text(tr("待补照片包", "待補照片包", "Photo needed") + (model.taskPhotoFilterMissing ? " ✓" : ""))
                        .font(.system(size: 10))
                        .foregroundColor(model.taskPhotoFilterMissing ? p.red : p.sub)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(model.taskPhotoFilterMissing ? p.red : p.line, lineWidth: model.taskPhotoFilterMissing ? 1.5 : 1))
            }
            .buttonStyle(.plain)
        }
    }

    private func kpiBox(title: String, value: String, color: Color) -> some View {
        let p = model.p
        return VStack(spacing: 2) {
            Text(value).font(.system(size: 20, weight: .bold)).foregroundColor(color)
            Text(title).font(.system(size: 10)).foregroundColor(p.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
    }

    /// 顶部全局提示条（P1-01 / P1-02）
    private var topHints: some View {
        let p = model.p
        let b = model.bundle
        let bc = b?.breakEvenOrders ?? 8
        let tier = tripTier()
        let pkgN = tripTotalPackages
        let ordN = tripTotalOrders
        let hMin = b?.tripTargetHoursMin ?? 2.5
        let hMax = b?.tripTargetHoursMax ?? 3.0
        return VStack(alignment: .leading, spacing: 6) {
            if pkgN > 0 || ordN > 0 {
                Text(tr("本趟 \(pkgN) 包 / \(ordN) 单 · 盈亏平衡目标 \(bc) 单" + (tier.isEmpty ? "" : " · \(tier)") + " · 含往返约 \(String(format: "%.1f", hMin))–\(String(format: "%.1f", hMax)) 小时",
                        "本趟 \(pkgN) 包 / \(ordN) 單 · 損益平衡目標 \(bc) 單" + (tier.isEmpty ? "" : " · \(tier)") + " · 含往返約 \(String(format: "%.1f", hMin))–\(String(format: "%.1f", hMax)) 小時",
                        "\(pkgN) pkg / \(ordN) orders · target \(bc) orders" + (tier.isEmpty ? "" : " · \(tier)") + " · ~\(String(format: "%.1f", hMin))–\(String(format: "%.1f", hMax)) h incl. return"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(p.text)
            }
            if let h = b?.historicCount, h > 0 {
                Text(tr("历史单 \(h) 单（仅查看凭证与记录）", "歷史單 \(h) 單（僅查看憑證與記錄）", "Historic orders: \(h) (view proof only)"))
                    .font(.system(size: 11)).foregroundColor(p.sub)
            }
            if let f = b?.futureCount, f > 0 {
                Text(tr("次日单 \(f) 单（按配送日送达）", "次日單 \(f) 單（按配送日送達）", "Next-day orders: \(f)"))
                    .font(.system(size: 11)).foregroundColor(p.blue)
            }
            if let pr = b?.priorityCount, pr > 0 {
                Text(tr("⚡ 优先配送 \(pr) 单", "⚡ 優先配送 \(pr) 單", "⚡ Priority orders: \(pr)"))
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(p.red)
            }
            if model.nav.active {
                Text(tr("🟢 已送达 · 🔵 待送达", "🟢 已送達 · 🔵 待送達", "🟢 Delivered · 🔵 Pending"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(p.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
    }

    private var waveChips: some View {
        let p = model.p
        let waves = model.bundle?.waves ?? []
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                waveChip(key: "", label: tr("全部波次", "全部波次", "All waves"))
                ForEach(waves, id: \.key) { w in
                    waveChip(key: w.key, label: w.label, wave: w)
                }
            }
        }
    }

    private func waveSub(_ w: SWave?) -> String {
        let cards: [STaskCard]
        if let w = w {
            let members = Set(w.memberOrderNos + w.repOrderNos)
            cards = model.cards.filter { !$0.isHistoric && !$0.isFuture && (members.contains($0.rep.orderNo) || $0.members.contains { members.contains($0.orderNo) }) }
        } else {
            cards = model.cards.filter { !$0.isHistoric && !$0.isFuture }
        }
        if cards.isEmpty { return "" }
        let state: String
        if w?.hasOut == true || cards.contains(where: { $0.anyOut }) { state = tr("配送中", "配送中", "Out") }
        else if (w?.hasPacking == true) || (cards.contains(where: { $0.anyPacking }) && !cards.contains(where: { $0.anyAssigned })) { state = tr("打包中", "打包中", "Packing") }
        else if w?.hasAssigned == true || cards.contains(where: { $0.anyAssigned }) { state = tr("待取货", "待取貨", "To pick") }
        else if cards.allSatisfy({ $0.allDone }) { state = tr("已完成", "已完成", "Done") }
        else { state = tr("已结束", "已結束", "Ended") }
        let unpicked = cards.filter { c in c.members.contains { $0.status == "assigned" } && !c.anyPacking }.reduce(0) { $0 + max($1.members.filter { $0.status == "assigned" }.count, 1) }
        if unpicked > 0 { return "\(state) · " + tr("未取货 \(unpicked)", "未取貨 \(unpicked)", "\(unpicked) unpicked") }
        let pkgCount = cards.count
        return pkgCount > 0 ? "\(state) · \(pkgCount) 包" : state
    }

    private func waveChip(key: String, label: String, wave: SWave? = nil) -> some View {
        let p = model.p
        let active = waveKey == key
        return Button {
            waveKey = key
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .foregroundColor(active ? .white : p.text)
                let sub = waveSub(wave)
                if !sub.isEmpty {
                    Text(sub).font(.system(size: 10)).foregroundColor(active ? .white.opacity(0.85) : p.sub)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? p.blue : p.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(active ? Color.clear : p.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var filterBar: some View {
        let p = model.p
        return HStack(spacing: 6) {
            ForEach(TaskFilter.allCases, id: \.self) { f in
                let active = filter == f && !model.taskPhotoFilterMissing
                Button {
                    model.taskPhotoFilterMissing = false
                    filter = f
                } label: {
                    Text(f.title)
                        .font(.system(size: 13, weight: active ? .semibold : .regular))
                        .foregroundColor(active ? p.text : p.sub)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(active ? p.card : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(active ? p.line : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            if model.taskPhotoFilterMissing {
                Button {
                    model.taskPhotoFilterMissing = false
                } label: {
                    Text(tr("待补照片 ✕", "待補照片 ✕", "Photo needed ✕"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.red))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.field))
    }

    private var batchBar: some View {
        let p = model.p
        let candidates = pendingPickCards
        let others = displayCards.filter { selectedIds.contains($0.id) && $0.anyAssigned && !$0.isFuture && !$0.isHistoric }
        let testMode = model.bundle?.isTestMode == true
        let testCands = model.testPickupCandidates()
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                ActionBtn(title: tr("全选待取", "全選待取", "Select all"), color: p.blue, disabled: batchBusy || candidates.isEmpty) {
                    for c in candidates { selectedIds.insert(c.id) }
                }
                ActionBtn(title: tr("批量取货（\(others.count)）", "批量取貨（\(others.count)）", "Pick up (\(others.count))"), color: p.accent, filled: true, disabled: batchBusy || others.isEmpty) {
                    Task { await runBatchPickup(others) }
                }
            }
            if testMode || model.testMode {
                let pkgCount = testCands.count
                let orderCount = testCands.reduce(0) { $0 + max($1.members.count, $1.pkg?.orderCount ?? 0) }
                ActionBtn(title: pkgCount > 0
                          ? tr("⚡ 测试：一键全部取货（\(pkgCount) 包 / \(orderCount) 单）", "⚡ 測試：一鍵全部取貨（\(pkgCount) 包 / \(orderCount) 單）", "⚡ Test: pick up all (\(pkgCount) pkg / \(orderCount) orders)")
                          : tr("⚡ 测试：暂无待取货", "⚡ 測試：暫無待取貨", "⚡ Test: nothing to pick up"),
                          color: p.red, filled: true, disabled: batchBusy || testCands.isEmpty) {
                    showPickupAllConfirm = true
                }
            }
            // 常驻扫码 / 手工输入入口（P1-09）
            Button {
                showScanner = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "keyboard").font(.system(size: 12))
                    Text(tr("输入或扫描取货码（ORD / SO / PK）", "輸入或掃描取貨碼（ORD / SO / PK）", "Enter / scan code (ORD / SO / PK)"))
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .foregroundColor(p.sub)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.field))
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyView: some View {
        let p = model.p
        return VStack(spacing: 10) {
            Image(systemName: "tray").font(.system(size: 34)).foregroundColor(p.sub)
            Text(model.taskPhotoFilterMissing
                 ? tr("没有待补照片的已送达包裹", "沒有待補照片的已送達包裹", "No delivered packages need photos")
                 : tr("当前筛选下没有任务", "目前篩選下沒有任務", "No tasks in this filter"))
                .font(.system(size: 14))
                .foregroundColor(p.sub)
            if !model.taskPhotoFilterMissing && (filter == .todo || filter == .all) && model.selfClaimEnabled {
                Button {
                    showScanner = true
                } label: {
                    Text(tr("📷 扫码接单", "📷 掃碼接單", "📷 Scan to claim"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(p.accent))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    // MARK: - 操作

    private func toggleSelect(_ card: STaskCard) {
        if selectedIds.contains(card.id) {
            selectedIds.remove(card.id)
        } else {
            selectedIds.insert(card.id)
        }
    }

    private func pickupConfirmText(_ card: STaskCard) -> String {
        var lines: [String] = []
        if let pk = card.pkg {
            lines.append(tr("包裹 \(pk.packageNo)：共 \(max(pk.orderCount, card.members.count)) 单", "包裹 \(pk.packageNo)：共 \(max(pk.orderCount, card.members.count)) 單", "Package \(pk.packageNo): \(max(pk.orderCount, card.members.count)) order(s)"))
            if pk.cashTotal > 0 {
                lines.append(tr("含现金 \(model.fmtMoney(pk.cashTotal, card.rep.currency))", "含現金 \(model.fmtMoney(pk.cashTotal, card.rep.currency))", "Includes cash \(model.fmtMoney(pk.cashTotal, card.rep.currency))"))
            }
        } else {
            lines.append(tr("订单 \(card.rep.orderNo)：\(card.rep.customerName)", "訂單 \(card.rep.orderNo)：\(card.rep.customerName)", "Order \(card.rep.orderNo): \(card.rep.customerName)"))
        }
        lines.append(tr("取货后进入配送中。", "取貨後進入配送中。", "Status becomes Out for delivery."))
        return lines.joined(separator: "\n")
    }

    private func onPickupTap(_ card: STaskCard) {
        pickConfirm = card
    }

    private func singleNav(_ card: STaskCard) {
        Task {
            let r = await model.nav.startSingle(card: card)
            if r.0 {
                model.activeTab = 2
            } else {
                model.fail(r.1)
            }
        }
    }

    private func runPickup(_ card: STaskCard) async {
        let r = await model.pickupCard(card)
        if r.0 { model.flash(r.1) } else { model.fail(r.1) }
        if r.0 { selectedIds.remove(card.id) }
    }

    private func runBatchPickup(_ cards: [STaskCard]) async {
        batchBusy = true
        defer { batchBusy = false }
        let r = await model.pickupBatch(cards)
        if r.0 {
            model.flash(r.1)
            selectedIds.removeAll()
        } else {
            model.fail(r.1)
        }
    }

    private func onArriveTap(_ card: STaskCard) {
        guard let primary = card.pkg.flatMap({ model.bundle?.primaryOrder(of: $0) }) ?? card.members.first ?? Optional(card.rep) else { return }
        if card.pkg?.arrivalCode == "FUTURE" || card.isFuture {
            model.fail(tr("次日单暂不可到达", "次日單暫不可到達", "Future orders cannot be marked arrived"))
            return
        }
        Task {
            let r = await model.arrive(orderNo: primary.orderNo)
            if r.0 { model.flash(r.1) } else { model.fail(r.1) }
        }
    }
}

// MARK: - 任务卡片（B2）

struct TaskCardRow: View {
    @EnvironmentObject var model: AppModel
    let card: STaskCard
    let selectable: Bool
    let isSelected: Bool
    var showTripToggle: Bool = false
    var tripOn: Bool = false
    let onToggle: () -> Void
    var onTrip: () -> Void = {}
    let onPickup: () -> Void
    let onArrive: () -> Void
    let onDeliver: () -> Void
    let onDefer: () -> Void
    let onProof: () -> Void
    var onNav: () -> Void = {}

    private var pk: SPackage? { card.pkg }
    private var rep: SOrder { card.rep }
    private var ms: [SOrder] { card.members }
    private var allFinished: Bool { ms.allSatisfy { $0.isFinished } }
    private var outMembers: [SOrder] { ms.filter { $0.isOut } }
    private var canPickup: Bool { card.isPendingPickup && !card.isFuture && !card.isHistoric }
    private var canArrive: Bool { !card.isFuture && !allFinished && !outMembers.isEmpty && (pk?.canArrive ?? true) }
    private var canDeliver: Bool { !card.isFuture && !allFinished && !outMembers.isEmpty && (pk?.canDeliver ?? true) }
    private var canDefer: Bool { !card.isFuture && !allFinished && !outMembers.isEmpty && (pk?.canDefer ?? true) }

    private var totalCash: Double {
        if let pk = pk { return pk.cashTotal }
        return ms.reduce(0) { $0 + ($1.isCash ? ($1.cashAmount > 0 ? $1.cashAmount : $1.total) : 0) }
    }
    private var totalCashAll: Double {
        if let pk = pk { return pk.cashAllTotal > 0 ? pk.cashAllTotal : pk.cashTotal }
        return totalCash
    }

    private var proofCount: Int {
        var n = 0
        for m in ms { n += model.bundle?.proofs(forOrderNo: m.orderNo).count ?? 0 }
        return n
    }

    var body: some View {
        let p = model.p
        let needsFix = pk?.isNeedsFix == true || ms.contains { $0.hasPhotoIssue }
        let fixColor = Color(red: 1.0, green: 0.55, blue: 0.0)
        return VStack(alignment: .leading, spacing: 9) {
            hintBars(p)
            header(p)
            if card.anyPacking && !card.anyOut {
                hintBar(tr("🧑‍🍳 厨房打包中 · 打包完成后才开放取货", "🧑‍🍳 廚房打包中 · 打包完成後才開放取貨", "🧑‍🍳 Packing · pickup opens after packing"), color: p.blue)
            }
            customerRow(p)
            addressRow(p)
            if !rep.note.isEmpty {
                Text(tr("客户备注：", "客戶備註：", "Note: ") + rep.note)
                    .font(.system(size: 12))
                    .foregroundColor(p.accent)
            }
            if ms.count > 1 || (pk?.orderCount ?? 0) > 1 {
                Text(ms.map { $0.orderNo }.joined(separator: " · "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(p.sub)
            }
            moneyAndMeta(p)
            if allFinished || pk?.isNeedsFix == true || proofCount > 0 {
                proofRow(p)
            }
            if showTripToggle {
                tripRow(p)
            }
            actionRow(p)
        }
        .card(p)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSelected ? p.accent : (needsFix ? fixColor : Color.clear), lineWidth: isSelected ? 2 : (needsFix ? 2 : 0))
        )
    }

    /// P1-20 优先 / 次日 / 历史 / 待补照片 提示条
    private func hintBars(_ p: AppPalette) -> some View {
        let fixColor = Color(red: 1.0, green: 0.55, blue: 0.0)
        let needsFix = pk?.isNeedsFix == true || ms.contains { $0.hasPhotoIssue }
        return VStack(alignment: .leading, spacing: 4) {
            if card.isHistoric {
                hintBar(tr("历史单 · 仅可查看凭证与记录", "歷史單 · 僅可查看憑證與記錄", "Historic · view only"), color: p.sub)
            }
            if card.isFuture {
                hintBar(tr("次日单 · 请按配送日再送达，暂不可到达", "次日單 · 請按配送日再送達，暫不可到達", "Future order · deliver on its date"), color: p.blue)
            }
            if rep.isPriority && !allFinished {
                hintBar(tr("⚡ 加急单 · 优先配送", "⚡ 加急單 · 優先配送", "⚡ Priority · deliver first"), color: p.red)
            }
            if needsFix && !allFinished {
                Button {
                    onProof()
                } label: {
                    HStack(spacing: 4) {
                        Text("📷 " + tr("待补照片 · 立即补传照片", "待補照片 · 立即補傳照片", "Photo needed · Add photos now"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fixColor))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func hintBar(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 3, height: 14)
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundColor(color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.opacity(0.10)))
    }

    /// P1-14 "加入本趟配送（整包一个停靠点）"勾选
    private func tripRow(_ p: AppPalette) -> some View {
        Button {
            onTrip()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tripOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundColor(tripOn ? p.accent : p.sub)
                Text(tr("加入本趟配送（整包一个停靠点）", "加入本趟配送（整包一個停靠點）", "Add to this trip (one stop per package)"))
                    .font(.system(size: 13, weight: tripOn ? .semibold : .regular))
                    .foregroundColor(tripOn ? p.text : p.sub)
                Spacer()
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tripOn ? p.accent.opacity(0.12) : p.field))
        }
        .buttonStyle(.plain)
        .disabled(model.nav.active)
        .opacity(model.nav.active ? 0.55 : 1)
    }

    private func navStopBadge() -> String? {
        guard model.nav.active else { return nil }
        guard let stop = model.nav.stops.first(where: { s in
            s.orderNo == rep.orderNo || s.packageNo == pk?.packageNo || ms.contains(where: { $0.orderNo == s.orderNo })
        }) else { return nil }
        return stop.arrived ? tr("导航已送达", "導航已送達", "Nav delivered") : tr("导航待送达", "導航待送達", "Nav pending")
    }

    private func statusInfo(_ p: AppPalette) -> (String, Color) {
        if card.allDone {
            let allCompleted = ms.allSatisfy { $0.status == "completed" }
            return (allCompleted ? tr("已完成", "已完成", "Completed") : tr("已送达", "已送達", "Delivered"), p.green)
        }
        if card.anyOut { return (tr("配送中", "配送中", "Out for delivery"), p.blue) }
        if card.anyAssigned { return (tr("待取货", "待取貨", "To pick up"), p.accent) }
        if card.anyPacking { return (tr("打包中", "打包中", "Packing"), p.blue) }
        return (rep.statusText, p.sub)
    }

    static func tierText(_ t: String) -> String {
        switch t {
        case "core": return tr("3小时达", "3小時達", "3h delivery")
        case "sameday": return tr("当日达", "當日達", "Same-day")
        case "far": return tr("夜间班", "夜間班", "Night batch")
        default: return t.isEmpty ? "" : t
        }
    }

    // 头部：包裹号 / 合并单数 / 状态 / 标记
    private func header(_ p: AppPalette) -> some View {
        var title = tr("订单 \(rep.orderNo)", "訂單 \(rep.orderNo)", "Order \(rep.orderNo)")
        if let k = pk, !k.packageNo.isEmpty {
            title = tr("包裹 \(k.packageNo)", "包裹 \(k.packageNo)", "Package \(k.packageNo)")
        }
        let si = statusInfo(p)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.text)
                if max(ms.count, pk?.orderCount ?? 0) > 1 {
                    Pill(text: tr("同客合包 \(max(ms.count, pk?.orderCount ?? 0)) 单", "同客合包 \(max(ms.count, pk?.orderCount ?? 0)) 單", "\(max(ms.count, pk?.orderCount ?? 0)) orders"), color: p.blue)
                }
                Spacer()
                Pill(text: si.0, color: si.1)
            }
            HStack(spacing: 5) {
                if rep.isPriority && !allFinished { Pill(text: tr("加急", "加急", "Priority"), color: p.red) }
                if pk?.isDeferred == true || ms.contains(where: { $0.isDeferred }) {
                    Pill(text: tr("暂缓待处理", "暫緩待處理", "Deferred"), color: p.accent)
                }
                if ms.contains(where: { $0.isRedeliveryReady }) {
                    Pill(text: tr("重新派送", "重新派送", "Redelivery"), color: p.blue)
                }
                if card.isFuture { Pill(text: tr("次日单", "次日單", "Future"), color: p.sub) }
                if card.isHistoric { Pill(text: tr("历史单", "歷史單", "Historic"), color: p.sub) }
                if card.merged { Pill(text: tr("同客合包", "同客合包", "Merged"), color: p.blue) }
                if let w = rep.waveLabel.nilIfEmpty { Pill(text: w, color: p.sub) }
                if let navBadge = navStopBadge() { Pill(text: navBadge, color: p.green) }
                let tt = TaskCardRow.tierText(rep.tier)
                if !tt.isEmpty { Pill(text: tt, color: p.blue) }
            }
        }
    }

    private func customerRow(_ p: AppPalette) -> some View {
        let phone = rep.phone
        return HStack(spacing: 8) {
            Image(systemName: "person.fill").font(.system(size: 12)).foregroundColor(p.sub)
            Text(rep.customerName.isEmpty ? "—" : rep.customerName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            if !phone.isEmpty {
                Text(phone).font(.system(size: 13)).foregroundColor(p.sub)
                Spacer()
                Button {
                    let digits = phone.filter { "0123456789+".contains($0) }
                    if let u = URL(string: "tel://\(digits)") { UIApplication.shared.open(u) }
                } label: {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 13))
                        .foregroundColor(p.green)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.field))
                }
                .buttonStyle(.plain)
            } else {
                Spacer()
            }
        }
    }

    private func addressText() -> String {
        if let k = pk, !k.stopAddress.isEmpty { return k.stopAddress }
        return rep.fullAddress
    }

    private var destLat: Double { pk?.stopLat ?? rep.destLat }
    private var destLng: Double { pk?.stopLng ?? rep.destLng }

    private func addressRow(_ p: AppPalette) -> some View {
        let addr = addressText()
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: 12)).foregroundColor(p.sub).padding(.top, 2)
                Text(addr.isEmpty ? tr("（无地址）", "（無地址）", "(No address)") : addr)
                    .font(.system(size: 13))
                    .foregroundColor(p.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ActionBtn(title: tr("复制地址", "複製地址", "Copy"), color: p.blue) {
                    UIPasteboard.general.string = [rep.customerName, rep.phone, addr].filter { !$0.isEmpty }.joined(separator: "\n")
                    model.flash(tr("已复制地址", "已複製地址", "Address copied"))
                }
                ActionBtn(title: tr("Android地图", "Android地圖", "Google Maps"), color: p.green) {
                    openGoogleMaps(lat: destLat, lng: destLng, address: addr)
                }
                ActionBtn(title: tr("Apple地图", "Apple地圖", "Apple Maps"), color: p.text) {
                    openAppleMaps(lat: destLat, lng: destLng, address: addr)
                }
            }
        }
    }

    private func membersList(_ p: AppPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(ms, id: \.orderNo) { m in
                HStack(spacing: 6) {
                    Text(m.orderNo).font(.system(size: 11, design: .monospaced)).foregroundColor(p.sub)
                    Text(m.customerName).font(.system(size: 12, weight: .medium)).foregroundColor(p.text)
                    Spacer()
                    if m.isCash { Pill(text: tr("现金", "現金", "Cash"), color: p.red) }
                    Text(model.fmtMoney(m.total, m.currency)).font(.system(size: 12, weight: .semibold)).foregroundColor(p.text)
                    Text(m.statusText).font(.system(size: 11)).foregroundColor(m.isFinished ? p.green : p.blue)
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.field))
    }

    private func moneyAndMeta(_ p: AppPalette) -> some View {
        let total = ms.reduce(0.0) { $0 + $1.total }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(model.fmtMoney(total, rep.currency))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.text)
                if totalCash > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "banknote.fill").font(.system(size: 11)).foregroundColor(p.red)
                        Text(tr("现金合计 \(model.fmtMoney(totalCash, rep.currency))", "現金合計 \(model.fmtMoney(totalCash, rep.currency))", "Cash \(model.fmtMoney(totalCash, rep.currency))"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(p.red)
                    }
                } else if totalCashAll > 0 {
                    Text(tr("现金合计 \(model.fmtMoney(totalCashAll, rep.currency))", "現金合計 \(model.fmtMoney(totalCashAll, rep.currency))", "Cash \(model.fmtMoney(totalCashAll, rep.currency))"))
                        .font(.system(size: 12))
                        .foregroundColor(p.sub)
                }
                Spacer()
                if !rep.payMethod.isEmpty {
                    Pill(text: rep.payMethod, color: p.sub)
                }
            }
            // P1-04 承诺送达
            if !rep.promiseText.isEmpty {
                Text(tr("承诺送达：", "承諾送達：", "Promised: ") + rep.promiseText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.text)
            }
            // P1-05 收款提示
            HStack(spacing: 4) {
                if totalCash > 0 || totalCashAll > 0 {
                    Text(tr("💵 需收现金", "💵 需收現金", "💵 Cash to collect"))
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(p.red)
                } else {
                    Text(tr("已在线支付", "已在線支付", "Paid online"))
                        .font(.system(size: 12)).foregroundColor(p.green)
                }
            }
            // P1-05 待回程原因
            if pk?.isDeferred == true || rep.isDeferred || ms.contains(where: { $0.isDeferred }) {
                let reason = !rep.deferReason.isEmpty ? rep.deferReason : (ms.first(where: { !$0.deferReason.isEmpty })?.deferReason ?? "")
                let ready = pk?.isRedeliveryReady == true || ms.contains(where: { $0.isRedeliveryReady })
                Text(tr("待回程原因：", "待回程原因：", "Return reason: ") + (reason.isEmpty ? tr("未填写", "未填寫", "—") : reason)
                     + " · " + (ready ? tr("客服已确认可回程", "客服已確認可回程", "CS confirmed return") : tr("等待客服确认", "等待客服確認", "Waiting CS")))
                    .font(.system(size: 12))
                    .foregroundColor(p.accent)
            }
            let meta = metricsText()
            if !meta.isEmpty {
                Text(meta)
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let timeline = timelineText()
            if !timeline.isEmpty {
                Text(timeline).font(.system(size: 11)).foregroundColor(p.sub)
            }
            if !rep.deferReason.isEmpty && (pk?.isDeferred == true || rep.isDeferred) {
                Text(tr("暂缓原因：", "暫緩原因：", "Deferred: ") + rep.deferReason + (rep.deferredAt.isEmpty ? "" : "（\(shortTime(rep.deferredAt))）"))
                    .font(.system(size: 12))
                    .foregroundColor(p.accent)
            }
        }
    }

    private func metricsText() -> String {
        var parts: [String] = []
        if !rep.deliveryDate.isEmpty { parts.append(tr("配送日 ", "配送日 ", "Date ") + rep.deliveryDate) }
        if !rep.promiseText.isEmpty { parts.append(rep.promiseText) } else if !rep.timeSlot.isEmpty { parts.append(rep.timeSlot) }
        if !rep.scheduleText.isEmpty { parts.append(rep.scheduleText) }
        if !rep.deliveryMethod.isEmpty { parts.append(rep.deliveryMethod) }
        if rep.deliveryAttempts > 0 { parts.append(tr("已试送 \(rep.deliveryAttempts) 次", "已試送 \(rep.deliveryAttempts) 次", "Attempts \(rep.deliveryAttempts)")) }
        return parts.joined(separator: " · ")
    }

    private func timelineText() -> String {
        var parts: [String] = []
        if !rep.createdAt.isEmpty { parts.append(tr("下单 ", "下單 ", "Created ") + shortTime(rep.createdAt)) }
        if !rep.deliveredAt.isEmpty { parts.append(tr("送达 ", "送達 ", "Delivered ") + shortTime(rep.deliveredAt)) }
        return parts.joined(separator: " · ")
    }

    private func proofRowsOfCard() -> [SProofRow] {
        guard let b = model.bundle else { return [] }
        var rows: [SProofRow] = []
        for m in ms { rows.append(contentsOf: b.proofs(forOrderNo: m.orderNo)) }
        return rows
    }

    private func proofRow(_ p: AppPalette) -> some View {
        let pk = self.pk
        var dCount = pk?.deliveryPhotoCount ?? 0
        var cCount = pk?.cashPhotoCount ?? 0
        if pk == nil {
            dCount = ms.reduce(0) { $0 + $1.proofDeliveryCount }
            cCount = ms.reduce(0) { $0 + $1.proofCashCount }
        }
        let needsFix = pk?.isNeedsFix == true || ms.contains { $0.hasPhotoIssue }
        let rows = proofRowsOfCard()
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: needsFix ? "exclamationmark.triangle.fill" : "photo.on.rectangle")
                    .font(.system(size: 12))
                    .foregroundColor(needsFix ? p.red : p.sub)
                Text(tr("交付照 \(dCount) · 现金照 \(cCount)", "交付照 \(dCount) · 現金照 \(cCount)", "Delivery \(dCount) · Cash \(cCount)"))
                    .font(.system(size: 12))
                    .foregroundColor(needsFix ? p.red : p.sub)
                if !rows.isEmpty {
                    Pill(text: tr("照片已上传 \(rows.count)", "照片已上傳 \(rows.count)", "Photos \(rows.count)"), color: p.green)
                }
                if needsFix {
                    Pill(text: tr("缺照片", "缺照片", "Photo needed"), color: p.red)
                    if pk?.isMissingDelivery == true || (pk == nil && ms.contains { $0.proofDeliveryCount == 0 }) {
                        Pill(text: tr("缺交付照", "缺交付照", "Missing delivery"), color: p.red)
                    }
                    if pk?.isMissingCash == true || (pk == nil && ms.contains { $0.proofCashRequired && !$0.proofCashOk }) {
                        Pill(text: tr("缺现金照", "缺現金照", "Missing cash"), color: p.red)
                    }
                }
                Spacer()
                Button {
                    onProof()
                } label: {
                    Text(needsFix ? "📷 " + tr("立即补传照片", "立即補傳照片", "Add photos now") : tr("查看凭证", "查看憑證", "View proof"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(needsFix ? p.red : p.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill((needsFix ? p.red : p.blue).opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            if !rows.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(rows.prefix(6)), id: \.id) { r in
                            ProofThumbView(proof: r)
                        }
                    }
                }
            }
        }
    }

    private func navButtonInfo() -> (String, Bool, Color)? {
        if card.isFuture || card.isHistoric || allFinished { return nil }
        let p = model.p
        let deferred = pk?.isDeferred == true || ms.contains(where: { $0.isDeferred })
        let ready = pk?.isRedeliveryReady == true || ms.contains(where: { $0.isRedeliveryReady })
        if deferred && !ready { return (tr("等待客服确认", "等待客服確認", "Waiting CS"), true, p.sub) }
        if card.anyPacking && !card.anyOut { return (tr("等待厨房打包", "等待廚房打包", "Packing"), true, p.sub) }
        if !card.anyOut && !card.allDone { return nil }
        if ready { return (tr("回程派送", "回程派送", "Return trip"), false, p.accent) }
        return (tr("导航", "導航", "Navigate"), false, p.blue)
    }

    private func actionRow(_ p: AppPalette) -> some View {
        var buttons: [AnyView] = []
        if selectable {
            buttons.append(AnyView(
                Button {
                    onToggle()
                } label: {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 22))
                        .foregroundColor(isSelected ? p.accent : p.sub)
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.plain)
            ))
        }
        if canPickup {
            buttons.append(AnyView(ActionBtn(title: tr("取货", "取貨", "Pick up"), color: p.accent, filled: true, action: onPickup)))
        }
        if canDeliver {
            buttons.append(AnyView(ActionBtn(title: tr("送达", "送達", "Delivered"), color: p.green, filled: true, action: onDeliver)))
        }
        if let nav = navButtonInfo() {
            buttons.append(AnyView(ActionBtn(title: nav.0, color: nav.2, disabled: nav.1, action: onNav)))
        }
        if buttons.isEmpty { return AnyView(EmptyView()) }
        return AnyView(
            HStack(spacing: 8) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, v in v }
            }
            .padding(.top, 2)
        )
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - 下线受阻弹窗（B4）

struct DutyBlockView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(tr("暂时无法下线", "暫時無法下線", "Cannot go offline yet"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        model.showDutyBlock = false
                        dismiss()
                    } label: {
                        Text(tr("关闭", "關閉", "Close")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.top, 18)

                if !model.dutyBlockDetail.isEmpty {
                    Text(model.dutyBlockDetail)
                        .font(.system(size: 13))
                        .foregroundColor(p.sub)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(model.dutyBlockers.enumerated()), id: \.offset) { _, b in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill").foregroundColor(p.red).font(.system(size: 14))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.message.isEmpty ? b.code : b.message)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(p.text)
                                    if !b.code.isEmpty {
                                        Text(b.code).font(.system(size: 11, design: .monospaced)).foregroundColor(p.sub)
                                    }
                                }
                                Spacer()
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
                        }
                    }
                }

                VStack(spacing: 10) {
                    if model.dutyBlockers.contains(where: { $0.code.uppercased().contains("PROOF") || $0.code.uppercased().contains("PHOTO") || $0.message.contains("照片") || $0.message.contains("凭证") }) || (model.bundle?.missingPhotoPackageCount ?? 0) > 0 {
                        Button {
                            model.showDutyBlock = false
                            model.taskPhotoFilterMissing = true
                            model.activeTab = 0
                            dismiss()
                        } label: {
                            Text(tr("去补传照片（\(model.bundle?.missingPhotoPackageCount ?? 0) 包）", "去補傳照片（\(model.bundle?.missingPhotoPackageCount ?? 0) 包）", "Fix missing photos (\(model.bundle?.missingPhotoPackageCount ?? 0))"))
                        }
                        .buttonStyle(PrimaryButtonStyle(color: p.accent))
                    }
                    Button {
                        model.showDutyBlock = false
                        dismiss()
                    } label: {
                        Text(tr("知道了", "知道了", "Got it"))
                    }
                    .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                }
                .padding(.bottom, 14)
            }
            .padding(.horizontal, 18)
        }
    }
}
