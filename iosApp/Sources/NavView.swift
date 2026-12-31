import SwiftUI
import UIKit
import AVFoundation

/// 导航页（2.4.0）：预览态 → 导航；地图折线 + 转向/车道引导 + 语音（静音/精简）+ 偏航重算 + 到站通知（录音回听）
/// + 客户位置 + 交通事件卡片 + 离站提示条 + 航点分组 + 步骤列表 + 暂缓/回家 + 单站导航
struct NavView: View {
    @EnvironmentObject var model: AppModel
    @State private var deliverTarget: STaskCard? = nil
    @State private var undeliverTarget: STaskCard? = nil
    @State private var showExitConfirm = false
    @State private var busyArrive = false
    @State private var busyBegin = false
    @State private var localMsg = ""
    @State private var showOptions = false
    @State private var showSteps = false
    @State private var zoomToken = 0
    @State private var zoomDir = 0
    @State private var playingRecId = ""
    @State private var audioPlayer: AVAudioPlayer? = nil

    private var nav: NavController { model.nav }

    var body: some View {
        let p = model.p
        if nav.previewing {
            previewView(p)
        } else if !nav.active {
            idleView(p)
        } else {
            ZStack(alignment: .top) {
                RouteMapView(
                    coords: nav.route?.coords ?? [],
                    pins: nav.mapPins,
                    courier: nav.courierPoint,
                    heading: nav.curHeading,
                    follow: nav.follow,
                    headingUp: nav.headingUp,
                    fitToken: nav.routeRev,
                    zoomToken: zoomToken,
                    zoomDir: zoomDir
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
                    if nav.leave?.phase == "prompt" {
                        leaveBar(p)
                    }
                    if !nav.fullscreen {
                        statusRow(p)
                    }
                    Spacer()

                    // 地图缩放/回正（P1-33）
                    HStack {
                        Spacer()
                        if !nav.fullscreen {
                            VStack(spacing: 6) {
                                mapCtrlBtn("plus", p) { zoom(1) }
                                mapCtrlBtn("minus", p) { zoom(-1) }
                                mapCtrlBtn("location.north.fill", p) {
                                    nav.follow = true
                                    nav.headingUp = false
                                }
                                mapCtrlBtn("arrow.triangle.turn.up.right.circle", p) {
                                    nav.headingUp.toggle()
                                    if nav.headingUp { nav.follow = true }
                                }
                            }
                            .padding(.trailing, 12)
                        }
                    }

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
            .onChange(of: nav.leave?.phase ?? "") { ph in
                if ph == "reason", let st = nav.currentStop, let c = model.cardForOrderNo(st.orderNo) {
                    undeliverTarget = c
                }
            }
        }
    }

    private func zoom(_ dir: Int) {
        zoomDir = dir
        zoomToken += 1
        nav.follow = false
    }

    private func mapCtrlBtn(_ name: String, _ p: AppPalette, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(p.text)
                .frame(width: 38, height: 38)
                .background(Circle().fill(p.card.opacity(0.95)))
                .overlay(Circle().stroke(p.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 预览态（P0-04）

    private func previewView(_ p: AppPalette) -> some View {
        ZStack(alignment: .top) {
            RouteMapView(
                coords: nav.route?.coords ?? [],
                pins: nav.mapPins,
                courier: nav.courierPoint,
                heading: nav.curHeading,
                follow: false,
                headingUp: false,
                fitToken: nav.routeRev,
                zoomToken: zoomToken,
                zoomDir: zoomDir
            )
            .ignoresSafeArea(edges: .top)

            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nav.standalone ? tr("单站导航预览", "單站導航預覽", "Single-stop preview") : tr("路线预览", "路線預覽", "Route preview"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(p.text)
                        let km = String(format: "%.1f", (nav.route?.distance ?? 0) / 1000.0)
                        let mn = "\(Int(((nav.route?.duration ?? 0) / 60.0).rounded()))"
                        Text(tr("共 \(nav.stops.count) 站 · \(km) km · 约 \(mn) 分钟", "共 \(nav.stops.count) 站 · \(km) km · 約 \(mn) 分鐘", "\(nav.stops.count) stops · \(km) km · ~\(mn) min"))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    Spacer()
                    Button {
                        nav.cancelPreview()
                        model.activeTab = 1
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(p.text)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(p.card))
                            .overlay(Circle().stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.card.opacity(0.97)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(p.line, lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.top, 6)

                if !localMsg.isEmpty {
                    BannerView(text: localMsg, color: p.red).padding(.horizontal, 12)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("站点顺序", "站點順序", "Stops")).font(.system(size: 13, weight: .semibold)).foregroundColor(p.text)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(nav.stops.enumerated()), id: \.element.id) { i, s in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(i + 1)")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(p.blue))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(s.name.isEmpty ? s.customerName : s.name).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                        if !s.address.isEmpty {
                                            Text(s.address).font(.system(size: 11)).foregroundColor(p.sub).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 190)
                    HStack(spacing: 8) {
                        ActionBtn(title: tr("返回路线页", "返回路線頁", "Back to Route"), color: p.sub) {
                            nav.cancelPreview()
                            model.activeTab = 1
                        }
                        ActionBtn(title: busyBegin ? tr("开始中…", "開始中…", "Starting…") : tr("开始导航", "開始導航", "Start navigation"), color: p.accent, filled: true, disabled: busyBegin) {
                            Task {
                                busyBegin = true
                                defer { busyBegin = false }
                                let r = await nav.begin()
                                if !r.0 { localMsg = r.1 }
                            }
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(p.bg.opacity(0.97)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(p.line, lineWidth: 1))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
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
            Text(tr("请到「路线」页勾选本趟站点并点击「开始导航」，或直接在任务卡点「导航」单站前往。",
                    "請到「路線」頁勾選本趟站點並點擊「開始導航」，或直接在任務卡點「導航」單站前往。",
                    "Go to Route and start navigation, or tap Navigate on a task card for single-stop navigation."))
                .font(.system(size: 12))
                .foregroundColor(p.sub)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            ActionBtn(title: tr("去路线页", "去路線頁", "Go to Route"), color: p.accent, filled: true) {
                model.activeTab = 1
            }
            .frame(width: 180)
            if !nav.navError.isEmpty {
                Text(nav.navError).font(.system(size: 12)).foregroundColor(p.red).padding(.horizontal, 30)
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
                Text(nav.standalone ? tr("单站导航", "單站導航", "Single stop") : (nav.stopSummary.isEmpty ? tr("导航中", "導航中", "Navigating") : nav.stopSummary))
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

            iconBtn(nav.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", active: nav.muted) {
                nav.toggleMuted()
            }
            iconBtn("slider.horizontal.3", active: showOptions) {
                showOptions = true
            }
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
        .sheet(isPresented: $showOptions) { optionsSheet(p) }
        .sheet(isPresented: $showSteps) { stepsSheet(p) }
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

    // MARK: - 设置 / 步骤列表

    private func optionsSheet(_ p: AppPalette) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("导航设置", "導航設定", "Navigation settings"))
                    .font(.system(size: 17, weight: .bold)).foregroundColor(p.text)
                Spacer()
                Button(tr("完成", "完成", "Done")) { showOptions = false }
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(p.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Form {
                Section(tr("播报", "播報", "Voice")) {
                    Toggle(tr("静音", "靜音", "Mute"), isOn: Binding(get: { nav.muted }, set: { _ in nav.toggleMuted() }))
                    Toggle(tr("精简播报", "精簡播報", "Concise voice"), isOn: Binding(get: { nav.concise }, set: { _ in nav.toggleConcise() }))
                }
                Section(tr("路线偏好", "路線偏好", "Routing")) {
                    Toggle(tr("避开高速", "避開高速", "Avoid highways"), isOn: Binding(get: { nav.avoidHighway }, set: { v in nav.setAvoid(highway: v, toll: nav.avoidToll) }))
                    Toggle(tr("避开收费", "避開收費", "Avoid tolls"), isOn: Binding(get: { nav.avoidToll }, set: { v in nav.setAvoid(highway: nav.avoidHighway, toll: v) }))
                    ActionBtn(title: nav.rerouting ? tr("重算中…", "重算中…", "Rerouting…") : tr("按新偏好重新规划", "按新偏好重新規劃", "Reroute with options"), color: p.accent, filled: true, disabled: nav.rerouting) {
                        Task { await nav.replan(auto: false) }
                        showOptions = false
                    }
                }
                Section(tr("路线", "路線", "Route")) {
                    Button(tr("查看导航步骤", "查看導航步驟", "View steps")) {
                        showOptions = false
                        showSteps = true
                    }
                }
            }
        }
        .background(p.bg.ignoresSafeArea())
    }

    private func stepsSheet(_ p: AppPalette) -> some View {
        let steps = nav.route?.legs.flatMap { $0.steps } ?? []
        return VStack(spacing: 0) {
            HStack {
                Text(tr("导航步骤", "導航步驟", "Steps"))
                    .font(.system(size: 17, weight: .bold)).foregroundColor(p.text)
                Spacer()
                Button(tr("完成", "完成", "Done")) { showSteps = false }
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(p.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: turnIcon(s.instruction))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(p.accent)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.instruction).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                if s.distance > 0 {
                                    Text(s.distance >= 1000 ? String(format: "%.1f km", s.distance / 1000) : "\(Int(s.distance.rounded())) m")
                                        .font(.system(size: 11)).foregroundColor(p.sub)
                                }
                            }
                            Spacer()
                            Text("\(i + 1)").font(.system(size: 11)).foregroundColor(p.sub)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card))
                    }
                }
                .padding(14)
            }
        }
        .background(p.bg.ignoresSafeArea())
    }

    // MARK: - 离站提示条（P0-08）

    private func leaveBar(_ p: AppPalette) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let rem = max(0, Int((nav.leave?.deadline ?? ctx.date).timeIntervalSince(ctx.date).rounded()))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.exclamationmark.fill").foregroundColor(p.accent)
                    Text(tr("您还在当前站点吗？", "您還在目前站點嗎？", "Still at this stop?"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(p.text)
                    Spacer()
                    Text("\(rem)s").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(p.accent)
                }
                Text(tr("超时未返回将按到访不遇自动暂缓，请选择：", "逾時未返回將按到訪不遇自動暫緩，請選擇：", "If you do not return in time it will be auto-deferred as not delivered."))
                    .font(.system(size: 11))
                    .foregroundColor(p.sub)
                HStack(spacing: 8) {
                    ActionBtn(title: tr("返回站点", "返回站點", "Back to stop"), color: p.green, filled: true) {
                        nav.leave = nil
                        nav.navSpeak(tr("已返回站点，继续配送", "已返回站點，繼續配送", "Back at the stop"))
                    }
                    ActionBtn(title: tr("跳过并记录原因", "略過並記錄原因", "Skip with reason"), color: p.red) {
                        if let st = nav.currentStop, let c = model.cardForOrderNo(st.orderNo) {
                            undeliverTarget = c
                        } else {
                            model.fail(tr("未找到当前站订单，请刷新后重试", "找不到目前站訂單，請重新整理後重試", "Current stop order not found. Refresh and retry."))
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card.opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(p.accent, lineWidth: 1.5))
            .padding(.horizontal, 12)
        }
    }

    // MARK: - 转向引导卡（含车道级引导 P1-27）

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
            if !nav.activeLanes.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(nav.activeLanes.enumerated()), id: \.offset) { i, lane in
                        let rec = nav.activeLaneRec.contains(i)
                        Text(laneGlyph(lane))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(rec ? .white : p.sub)
                            .frame(minWidth: 34)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(rec ? p.green : p.field))
                    }
                    Spacer()
                    Text(tr("推荐车道", "推薦車道", "Rec. lane")).font(.system(size: 10)).foregroundColor(p.sub)
                }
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

    private func laneGlyph(_ lane: SLaneInfo) -> String {
        lane.indications.map { ind -> String in
            switch ind {
            case "left", "slight_left", "sharp_left": return "↰"
            case "right", "slight_right", "sharp_right": return "↱"
            case "uturn": return "↶"
            case "straight": return "↑"
            default: return "•"
            }
        }.joined()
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

    // MARK: - 状态行（多通知 / 录音回听 / 客户位置 / 交通事件卡片）

    private func statusRow(_ p: AppPalette) -> some View {
        VStack(spacing: 6) {
            if !nav.arrivalNotices.isEmpty {
                let shown = Array(nav.arrivalNotices.prefix(2))
                ForEach(Array(shown.enumerated()), id: \.offset) { _, a in
                    HStack(spacing: 8) {
                        Image(systemName: "phone.badge.waveform.fill").foregroundColor(p.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.text).font(.system(size: 12, weight: .semibold)).foregroundColor(p.text).lineLimit(2)
                            if a.hasRecording && !a.sessionId.isEmpty {
                                Button {
                                    toggleRec(a.sessionId)
                                } label: {
                                    Text(playingRecId == a.sessionId ? tr("⏸ 暂停回听", "⏸ 暫停回聽", "⏸ Pause") : tr("▶ 回听通话录音", "▶ 回聽通話錄音", "▶ Replay recording"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(p.blue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                        if let st = nav.currentStop, !st.phone.isEmpty {
                            Button {
                                let cleaned = st.phone.filter { "+0123456789".contains($0) }
                                if let u = URL(string: "tel://\(cleaned)") { UIApplication.shared.open(u) }
                            } label: {
                                Image(systemName: "phone.fill").foregroundColor(p.green).font(.system(size: 13))
                            }
                            .buttonStyle(.plain)
                        }
                        Pill(text: arrivalStatusShort(a.status, p), color: arrivalStatusColor(a.status, p))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.card.opacity(0.97)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
                }
                if nav.arrivalNotices.count > shown.count {
                    Text(tr("还有 \(nav.arrivalNotices.count - shown.count) 条提醒", "還有 \(nav.arrivalNotices.count - shown.count) 條提醒", "\(nav.arrivalNotices.count - shown.count) more notice(s)"))
                        .font(.system(size: 11)).foregroundColor(p.sub)
                }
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
                VStack(alignment: .leading, spacing: 5) {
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
                                Text(tr("全部避开", "全部避開", "Avoid all")).font(.system(size: 12, weight: .semibold)).foregroundColor(p.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    let detail = Array(nav.trafficDetail.prefix(2))
                    ForEach(detail) { e in
                        HStack(alignment: .top, spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(e.title.isEmpty ? trafficTypeLabel(e.type) : e.title)" + (e.road.isEmpty ? "" : " · \(e.road)"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(p.text)
                                let sub = [e.desc, e.source.isEmpty ? "" : tr("来源：\(e.source)", "來源：\(e.source)", "Source: \(e.source)")].filter { !$0.isEmpty }.joined(separator: " · ")
                                if !sub.isEmpty {
                                    Text(sub).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(2)
                                }
                            }
                            Spacer()
                            Button {
                                Task { await nav.avoidEvent(e.id) }
                            } label: {
                                Text(tr("避开", "避開", "Avoid")).font(.system(size: 11, weight: .semibold)).foregroundColor(p.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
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

    private func trafficTypeLabel(_ t: String) -> String {
        let s = t.lowercased()
        if s.contains("jam") || s.contains("congest") { return tr("拥堵", "壅塞", "Traffic") }
        if s.contains("accident") { return tr("事故", "事故", "Accident") }
        if s.contains("closure") || s.contains("closed") { return tr("封路", "封路", "Closure") }
        if s.contains("roadwork") || s.contains("construction") { return tr("施工", "施工", "Roadwork") }
        return t.isEmpty ? tr("交通事件", "交通事件", "Event") : t
    }

    private func arrivalStatusShort(_ s: String, _ p: AppPalette) -> String {
        if s == "answered" { return tr("已接听", "已接聽", "Answered") }
        if s == "choice" { return tr("已选择", "已選擇", "Chosen") }
        if s == "no_answer" || s == "failed" || s == "declined" { return tr("未接听", "未接聽", "No answer") }
        if s == "completed" || s == "ended" { return tr("已结束", "已結束", "Ended") }
        return tr("通知中", "通知中", "Notifying")
    }

    private func arrivalStatusColor(_ s: String, _ p: AppPalette) -> Color {
        if s == "answered" || s == "choice" { return p.green }
        if s == "no_answer" || s == "failed" || s == "declined" { return p.red }
        return p.accent
    }

    private func toggleRec(_ sid: String) {
        if playingRecId == sid {
            audioPlayer?.pause()
            playingRecId = ""
            return
        }
        Task {
            guard let b64 = await model.loadArrivalRecordingBase64(id: sid), let data = Data(base64Encoded: b64) else {
                model.fail(tr("录音播放失败，请稍后重试", "錄音播放失敗，請稍後重試", "Recording playback failed"))
                return
            }
            do {
                audioPlayer = try AVAudioPlayer(data: data)
                audioPlayer?.play()
                playingRecId = sid
            } catch {
                model.fail(tr("录音播放失败，请稍后重试", "錄音播放失敗，請稍後重試", "Recording playback failed"))
            }
        }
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
                        // P1-31 航点分组信息
                        if let g = nav.waypointGroup(for: nav.idx), g.count > 1 {
                            Text(tr("同途经点：第 \(g.start + 1)-\(g.end + 1) 站，共 \(g.count) 件", "同途經點：第 \(g.start + 1)-\(g.end + 1) 站，共 \(g.count) 件", "Same waypoint: stops \(g.start + 1)-\(g.end + 1), \(g.count) items"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(p.accent)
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
                    if !nav.standalone {
                        ActionBtn(title: tr("暂缓此站", "暫緩此站", "Hold stop"), color: p.red) {
                            Task { await nav.holdCurrent() }
                        }
                    }
                    ActionBtn(title: nav.standalone ? tr("完成单站导航", "完成單站導航", "Finish") : tr("下一站", "下一站", "Next stop"), color: p.accent, filled: true) {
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
            Text(nav.standalone ? tr("将结束本次单站导航。", "將結束本次單站導航。", "This single-stop navigation will end.") : tr("退出后服务端导航会话将结束，之后可在路线页重新开始。", "退出後服務端導航工作階段將結束，之後可在路線頁重新開始。", "The server navigation session will end; you can restart from Route."))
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
