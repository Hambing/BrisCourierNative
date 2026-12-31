import Foundation
import SwiftUI
import CoreLocation
import Shared

/// 原生导航引擎：服务端导航会话（preflight / route / sync / progress / session / action）+ 路线几何 + 转向播报
/// + 偏航重算 + 到站通知 + 客户实时位置 + 交通事件。状态由本类持有，AppModel 通过 `model.nav` 暴露。
@MainActor
final class NavController: ObservableObject {
    weak var model: AppModel?

    @Published var active: Bool = false
    @Published var stops: [SNavStop] = []
    @Published var idx: Int = 0
    @Published var waveKey: String = ""
    @Published var mode: String = "all"
    @Published var walkMode: Bool = false
    @Published var fullscreen: Bool = false
    @Published var headingUp: Bool = false
    @Published var follow: Bool = false
    @Published var route: SNavRoute? = nil
    @Published var routeRev: Int = 0
    @Published var guideText: String = ""
    @Published var guideDist: Double = 0
    @Published var remainingDist: Double = 0
    @Published var remainingMin: Double = 0
    @Published var offRoute: Bool = false
    @Published var rerouting: Bool = false
    @Published var navError: String = ""
    @Published var autoDeferredNote: String = ""
    @Published var customer: SNavCustomer? = nil
    @Published var trafficEvents: [STrafficEvent] = []
    @Published var trafficOnRoute: Int = 0
    @Published var arrivalInfo: SArrivalNoticeInfo? = nil
    @Published var nearStop: Bool = false
    @Published var serverNavSupported: Bool = true
    @Published var startedISO: String = ""
    // 3.5.9 对齐：预览态 / 单目标导航 / 设置 / 车道 / 离站 / 航点组 / 多通知
    @Published var previewing: Bool = false
    @Published var standalone: Bool = false
    @Published var muted: Bool = UserDefaults.standard.bool(forKey: "bris_nav_muted")
    @Published var concise: Bool = UserDefaults.standard.bool(forKey: "bris_nav_concise")
    @Published var avoidHighway: Bool = UserDefaults.standard.bool(forKey: "bris_nav_avoid_highway")
    @Published var avoidToll: Bool = UserDefaults.standard.bool(forKey: "bris_nav_avoid_toll")
    @Published var activeLanes: [SLaneInfo] = []
    @Published var activeLaneRec: [Int] = []
    @Published var activeLaneText: String = ""
    @Published var leave: SLeaveInfo? = nil
    @Published var waypointGroups: [SWaypointGroup] = []
    @Published var arrivalNotices: [SArrivalNoticeInfo] = []
    @Published var blockers: [String] = []
    @Published var trafficDetail: [STrafficEvent] = []

    // 位置与节奏（内部）
    var curLat: Double = 0
    var curLng: Double = 0
    var curAcc: Double = 0
    var curSpeed: Double = 0
    var curHeading: Double = 0
    var lastFixAt: Date = .distantPast
    private var stepIdx: Int = -1
    private var offRouteSince: Date? = nil
    private var lastRerouteAt: Date = .distantPast
    private var lastProgressAt: Date = .distantPast
    private var lastCustomerAt: Date = .distantPast
    private var lastArrivalAt: Date = .distantPast
    private var lastTrafficAt: Date = .distantPast
    private var lastSessionSave: Date = .distantPast
    private var lastSpeedSpeakAt: Date = .distantPast
    private var lastNearSpeakIdx: Int = -1
    private var busyProgress = false
    private var busyCustomer = false
    private var busyArrival = false
    private var busyTraffic = false
    private var busySession = false
    private var arrivalSeen = Set<String>()
    private var resumeChecked = false
    private var leavePromptedAt: Date = .distantPast
    private var lastLaneKey: String = ""

    var currentStop: SNavStop? {
        guard idx >= 0, idx < stops.count else { return nil }
        return stops[idx]
    }

    var nextStop: SNavStop? {
        guard idx + 1 < stops.count else { return nil }
        return stops[idx + 1]
    }

    var totalKm: Double { remainingDist / 1000.0 }
    var rules: SRules { model?.rules ?? SRules.fallback }

    // MARK: - 开始导航（预览 → 开始）+ 单目标导航

    /// 旧入口保留：prepare + begin 一体
    func start(waveKey: String, cards: [STaskCard], keepOrder: Bool) async -> (Bool, String) {
        let r = await prepare(waveKey: waveKey, cards: cards, keepOrder: keepOrder)
        if !r.0 { return r }
        return await begin()
    }

    /// 路线预览：只做前置校验/排序/取路线，不创建服务端会话、不上报位置共享
    func prepare(waveKey: String, cards: [STaskCard], keepOrder: Bool) async -> (Bool, String) {
        guard let model = model else { return (false, "内部错误") }
        if active { return (false, tr("已在导航中，请先退出导航", "已在導航中，請先退出導航", "Already navigating. Exit navigation first.")) }
        if previewing { cancelPreview(silent: true) }
        navError = ""
        blockers = []

        // P0-8 未取货拦截
        let unpicked = cards.filter { c in !c.members.allSatisfy { $0.isPicked } }
        if !unpicked.isEmpty {
            return (false, tr("还有 \(unpicked.count) 包未取货，取货后才能开始导航", "還有 \(unpicked.count) 包未取貨，取貨後才能開始導航", "\(unpicked.count) package(s) not picked up yet. Pick them up before navigating."))
        }
        // P0-8 待客服确认（到访不遇未确认可再派）
        let waiting = cards.filter { c in (c.pkg?.previewGroup == "deferred") && !(c.pkg?.isRedeliveryReady ?? false) }
        if !waiting.isEmpty {
            return (false, tr("有 \(waiting.count) 单等待客服确认，暂不能导航", "有 \(waiting.count) 單等待客服確認，暫不能導航", "\(waiting.count) order(s) awaiting dispatcher confirmation cannot be navigated yet."))
        }

        await model.loadRulesIfNeeded()
        if !rules.navEnabled {
            return (false, tr("当前站点已关闭导航", "目前站點已關閉導航", "Navigation is disabled for this site"))
        }

        let orderNos = cards.map { card -> String in
            if let pk = card.pkg, !pk.primaryOrderNo.isEmpty { return pk.primaryOrderNo }
            return card.rep.orderNo
        }
        if orderNos.isEmpty { return (false, tr("没有可导航的站点", "沒有可導航的站點", "No navigable stops")) }

        // nav/preflight：服务端前置校验（订单状态/地址/待确认等），拦截逐站列出（P1-35）
        do {
            let resp = parseJsonDict(try await model.client.postRaw(path: "nav/preflight", bodyJson: jsonString(["orderNos": orderNos])))
            if jBool(resp["ok"]) == false {
                let list = jArr(resp["blockers"]).map { jDict($0) }
                if !list.isEmpty {
                    var lines: [String] = []
                    for b in list {
                        let no = jStr(b["orderNo"]).isEmpty ? jStr(b["packageNo"]) : jStr(b["orderNo"])
                        let reason = jStr(b["reason"]).isEmpty ? (jStr(b["message"]).isEmpty ? jStr(b["code"]) : jStr(b["message"])) : jStr(b["reason"])
                        let who = jStr(b["customerName"])
                        lines.append(tr("订单 \(no)\(who.isEmpty ? "" : " · \(who)")：\(reason)", "訂單 \(no)\(who.isEmpty ? "" : " · \(who)")：\(reason)", "Order \(no)\(who.isEmpty ? "" : " · \(who)"): \(reason)"))
                    }
                    blockers = lines
                    return (false, tr("暂不能导航：", "暫不能導航：", "Cannot navigate:") + "\n" + lines.joined(separator: "\n"))
                }
                let msg = jStr(resp["message"])
                if !msg.isEmpty { return (false, msg) }
            }
        } catch {
            if model.handleCommon(error) { return (false, error.cMessage) }
            if error.cStatus == 404 {
                serverNavSupported = false
            } else if error.cCode == "NETWORK" {
                return (false, tr("网络不可用，无法开始导航", "網路不可用，無法開始導航", "Network unavailable. Cannot start navigation."))
            }
        }

        // 起点：15 分钟内本机定位，否则仓库
        let startFix = model.freshFix(maxAge: 900)
        let startLat = startFix.lat
        let startLng = startFix.lng
        if startLat == 0 && startLng == 0 {
            return (false, tr("缺少起点坐标（未定位且未配置仓库坐标）", "缺少起點座標（未定位且未設定倉庫座標）", "Missing start point (no GPS fix and no warehouse coordinates)"))
        }

        // 站点坐标
        struct RawStop { let card: STaskCard }
        var valid: [STaskCard] = []
        var pts: [GeoCoordPoint] = []
        for c in cards {
            guard let (lat, lng) = coordsOf(c) else { continue }
            valid.append(c)
            pts.append(GeoCoordPoint(orderNo: primaryNoOf(c), lat: lat, lng: lng, group: c.pkg?.previewGroup ?? "normal"))
        }
        if pts.isEmpty { return (false, tr("没有可导航的站点（缺少地址坐标）", "沒有可導航的站點（缺少地址座標）", "No navigable stops (missing coordinates)")) }
        let group = valid.first?.pkg?.previewGroup ?? "all"
        let navMode: String = group == "deferred" ? "single" : "all"

        // 服务端排序（route/plan），保留手动顺序时 preserveOrder
        var orderedNos = pts.map { $0.orderNo }
        if let plan = await model.requestRoutePlan(startLat: startLat, startLng: startLng, points: pts, preserveOrder: keepOrder, taskPreview: false), !plan.orderNos.isEmpty {
            orderedNos = plan.orderNos
        }
        let byNo = Dictionary(uniqueKeysWithValues: valid.map { (primaryNoOf($0), $0) })
        var built: [SNavStop] = []
        for no in orderedNos {
            guard let c = byNo[no], let (lat, lng) = coordsOf(c) else { continue }
            let pk = c.pkg
            built.append(SNavStop(
                id: no,
                orderNo: no,
                packageNo: pk?.packageNo ?? c.rep.packageNo,
                name: pk?.stopName.isEmpty == false ? (pk?.stopName ?? "") : c.rep.customerName,
                address: pk?.stopAddress.isEmpty == false ? (pk?.stopAddress ?? "") : c.rep.fullAddress,
                lat: lat,
                lng: lng,
                orderNos: c.members.map { $0.orderNo },
                customerName: c.rep.customerName,
                hold: false,
                arrived: false
            ))
        }
        if built.isEmpty { return (false, tr("服务端未返回可导航站点", "服務端未返回可導航站點", "No navigable stops returned")) }

        standalone = false
        setupPreview(stops: built, waveKey: waveKey, navMode: navMode, startLat: startLat, startLng: startLng, model: model)
        if let r = await fetchRoute(fromLat: curLat, fromLng: curLng, stops: Array(stops[idx...])) {
            route = r
            routeRev += 1
        } else {
            route = fallbackStraightRoute(fromLat: curLat, fromLng: curLng, stops: Array(stops[idx...]))
            routeRev += 1
        }
        updateGuide()
        let kmText = String(format: "%.1f", max(remainingDist, route?.distance ?? 0) / 1000.0)
        let minText = "\(Int((route?.duration ?? 0) / 60.0))"
        navSpeak(tr("路线预览，共 \(stops.count) 站，全程 \(kmText) 公里，约 \(minText) 分钟，请点开始导航", "路線預覽，共 \(stops.count) 站，全程 \(kmText) 公里，約 \(minText) 分鐘，請點開始導航", "Route preview: \(stops.count) stops, \(kmText) km, about \(minText) minutes. Tap Start."), force: true)
        return (true, tr("路线预览已就绪", "路線預覽已就緒", "Route preview ready"))
    }

    /// 单包直接导航（网页 navOne）：本地单目标模式，不建服务端会话
    func startSingle(card: STaskCard) async -> (Bool, String) {
        guard let model = model else { return (false, "内部错误") }
        if active { return (false, tr("已在导航中，请先退出导航", "已在導航中，請先退出導航", "Already navigating. Exit navigation first.")) }
        if previewing { cancelPreview(silent: true) }
        navError = ""
        blockers = []
        if (card.pkg?.previewGroup == "deferred") && !(card.pkg?.isRedeliveryReady ?? false) {
            return (false, tr("该包裹到访不遇，等待客服确认可再次派送", "該包裹到訪不遇，等待客服確認可再次派送", "This package was deferred — awaiting customer service confirmation"))
        }
        await model.loadRulesIfNeeded()
        guard let (lat, lng) = coordsOf(card) else {
            return (false, tr("该站点缺少地址坐标", "該站點缺少地址座標", "This stop has no coordinates"))
        }
        let fix = model.freshFix(maxAge: 900)
        let startLat = fix.lat, startLng = fix.lng
        if startLat == 0 && startLng == 0 {
            return (false, tr("缺少起点坐标（未定位且未配置仓库坐标）", "缺少起點座標（未定位且未設定倉庫座標）", "Missing start point (no GPS fix and no warehouse coordinates)"))
        }
        let no = primaryNoOf(card)
        let pk = card.pkg
        let stop = SNavStop(
            id: no,
            orderNo: no,
            packageNo: pk?.packageNo ?? card.rep.packageNo,
            name: pk?.stopName.isEmpty == false ? (pk?.stopName ?? "") : card.rep.customerName,
            address: pk?.stopAddress.isEmpty == false ? (pk?.stopAddress ?? "") : card.rep.fullAddress,
            lat: lat,
            lng: lng,
            orderNos: card.members.map { $0.orderNo },
            customerName: card.rep.customerName,
            hold: false,
            arrived: false
        )
        standalone = true
        setupPreview(stops: [stop], waveKey: "", navMode: "single", startLat: startLat, startLng: startLng, model: model)
        if let r = await fetchRoute(fromLat: curLat, fromLng: curLng, stops: [stop]) {
            route = r
            routeRev += 1
        } else {
            route = fallbackStraightRoute(fromLat: curLat, fromLng: curLng, stops: [stop])
            routeRev += 1
        }
        updateGuide()
        return (true, tr("已打开单站导航预览", "已開啟單站導航預覽", "Single-stop navigation preview ready"))
    }

    private func setupPreview(stops built: [SNavStop], waveKey: String, navMode: String, startLat: Double, startLng: Double, model: AppModel) {
        stops = built
        idx = 0
        self.waveKey = waveKey
        mode = navMode
        walkMode = false
        route = nil
        guideText = ""
        guideDist = 0
        remainingDist = 0
        remainingMin = 0
        stepIdx = -1
        offRoute = false
        offRouteSince = nil
        customer = nil
        trafficEvents = []
        trafficOnRoute = 0
        trafficDetail = []
        arrivalInfo = nil
        arrivalNotices = []
        leave = nil
        waypointGroups = []
        activeLanes = []
        activeLaneRec = []
        activeLaneText = ""
        lastLaneKey = ""
        nearStop = false
        lastNearSpeakIdx = -1
        arrivalSeen = []
        navError = ""
        autoDeferredNote = ""
        curLat = model.hasLocationFix ? model.myLat : startLat
        curLng = model.hasLocationFix ? model.myLng : startLng
        curAcc = model.myAcc
        lastFixAt = model.hasLocationFix ? Date() : .distantPast
        previewing = true
        follow = true
    }

    /// 从预览进入正式导航（创建服务端会话 / 开启位置共享 / 开始上报）
    func begin() async -> (Bool, String) {
        guard let model = model else { return (false, "内部错误") }
        guard previewing || active else { return (false, tr("没有可开始的路线", "沒有可開始的路線", "No route to start")) }
        if !previewing && active { return (true, tr("导航已开始", "導航已開始", "Navigation started")) }
        previewing = false
        active = true
        startedISO = ISO8601DateFormatter().string(from: Date())
        lastProgressAt = .distantPast
        lastCustomerAt = .distantPast
        lastArrivalAt = .distantPast
        lastTrafficAt = .distantPast
        lastSessionSave = .distantPast
        follow = true
        if rules.locationEnabled && !model.locationSharing {
            model.setLocationSharing(true)
        }
        let kmText = String(format: "%.1f", max(remainingDist, route?.distance ?? 0) / 1000.0)
        let minText = "\(Int((route?.duration ?? 0) / 60.0))"
        navSpeak(tr("开始导航，共 \(stops.count) 站，全程 \(kmText) 公里，约 \(minText) 分钟", "開始導航，共 \(stops.count) 站，全程 \(kmText) 公里，約 \(minText) 分鐘", "Navigation started. \(stops.count) stops, \(kmText) km, about \(minText) minutes."), force: true)
        if !standalone {
            await syncStops()
            await saveSession(force: true)
            groupStops()
        }
        return (true, tr("导航已开始", "導航已開始", "Navigation started"))
    }

    func cancelPreview(silent: Bool = false) {
        previewing = false
        stops = []
        idx = 0
        route = nil
        guideText = ""
        guideDist = 0
        remainingDist = 0
        remainingMin = 0
        offRoute = false
        offRouteSince = nil
        rerouting = false
        customer = nil
        trafficEvents = []
        trafficOnRoute = 0
        trafficDetail = []
        arrivalInfo = nil
        arrivalNotices = []
        leave = nil
        waypointGroups = []
        activeLanes = []
        activeLaneRec = []
        activeLaneText = ""
        nearStop = false
        fullscreen = false
        follow = false
        if !silent { SpeechEngine.shared.stop() }
    }

    /// 语音播报统一入口（支持静音/精简）
    func navSpeak(_ text: String, force: Bool = false, minGap: TimeInterval = 1.2) {
        if muted { return }
        if concise && !force {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.contains("测速") || t.contains("限速") { return }
        }
        SpeechEngine.shared.speak(text, force: force, minGap: minGap)
    }

    func toggleMuted() {
        muted.toggle()
        UserDefaults.standard.set(muted, forKey: "bris_nav_muted")
        if muted { SpeechEngine.shared.stop() }
    }

    func toggleConcise() {
        concise.toggle()
        UserDefaults.standard.set(concise, forKey: "bris_nav_concise")
    }

    func setAvoid(highway: Bool, toll: Bool) {
        avoidHighway = highway
        avoidToll = toll
        UserDefaults.standard.set(highway, forKey: "bris_nav_avoid_highway")
        UserDefaults.standard.set(toll, forKey: "bris_nav_avoid_toll")
    }

    /// 航点分组（同途经点多站）：服务端 nav/group-stops 唯一裁决
    func groupStops() {
        guard let model = model, !stops.isEmpty, !standalone else { return }
        let minimal: [[String: Any]] = stops.map { s in
            [
                "isHome": s.orderNo == "home",
                "lat": s.lat,
                "lng": s.lng,
                "address": s.address,
                "packageNo": s.packageNo,
                "orderNo": s.orderNo,
                "orderNos": s.orderNos
            ]
        }
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let text = try await model.client.postRaw(path: "nav/group-stops", bodyJson: jsonString(["stops": minimal]))
                let d = parseJsonDict(text)
                guard jBool(d["ok"]) else { return }
                var gs: [SWaypointGroup] = []
                for item in jArr(d["groups"]) {
                    let g = jDict(item)
                    let st = jInt(g["start"]), en = jInt(g["end"])
                    if en < st { continue }
                    gs.append(SWaypointGroup(id: st, start: st, end: en, count: max(1, jInt(g["count"])), lat: jDbl(g["lat"]), lng: jDbl(g["lng"])))
                }
                if !gs.isEmpty { self.waypointGroups = gs }
            } catch { /* 失败按单站占位 */ }
        }
    }

    /// 当前站所属航点组（无服务端分组时按单站）
    func waypointGroup(for i: Int) -> SWaypointGroup? {
        if let g = waypointGroups.first(where: { i >= $0.start && i <= $0.end }) { return g }
        guard i >= 0, i < stops.count else { return nil }
        let s = stops[i]
        return SWaypointGroup(id: i, start: i, end: i, count: 1, lat: s.lat, lng: s.lng)
    }

    // MARK: - 结束 / 退出

    func exit(speak: Bool = false) async {
        guard let model = model else { return }
        let wasActive = active
        if wasActive && !standalone && serverNavSupported {
            _ = try? await model.client.postRaw(path: "nav/session", bodyJson: jsonString(["active": false]))
            _ = try? await model.client.postRaw(path: "nav/sync", bodyJson: jsonString(["active": false]))
        }
        previewing = false
        standalone = false
        leave = nil
        waypointGroups = []
        arrivalNotices = []
        trafficDetail = []
        activeLanes = []
        activeLaneRec = []
        activeLaneText = ""
        active = false
        stops = []
        idx = 0
        route = nil
        guideText = ""
        guideDist = 0
        remainingDist = 0
        remainingMin = 0
        offRoute = false
        offRouteSince = nil
        rerouting = false
        customer = nil
        trafficEvents = []
        trafficOnRoute = 0
        arrivalInfo = nil
        nearStop = false
        fullscreen = false
        follow = false
        SpeechEngine.shared.stop()
        if speak {
            navSpeak(tr("已退出导航", "已退出導航", "Navigation ended"))
        }
    }

    func finish() async {
        if let last = stops.last { _ = last }
        navSpeak(tr("全部站点已完成导航", "全部站點已完成導航", "All stops completed"), force: true)
        await exit(speak: true)
    }

    // MARK: - 位置回调 / 引导计算

    func onLocation(lat: Double, lng: Double, acc: Double, speed: Double, heading: Double) {
        curLat = lat
        curLng = lng
        curAcc = acc
        curSpeed = speed
        curHeading = heading
        lastFixAt = Date()
        guard active else { return }
        updateGuide()
        checkNearStop()
    }

    private func checkNearStop() {
        guard let st = currentStop, !st.arrived, curLat != 0 else { return }
        let d = NavGeo.haversine(curLat, curLng, st.lat, st.lng)
        let near = d <= rules.arriveNearM
        let was = nearStop
        nearStop = near
        if near && !was && lastNearSpeakIdx != idx {
            lastNearSpeakIdx = idx
            let nm = st.name.isEmpty ? st.customerName : st.name
            navSpeak(tr("已到达 \(nm) 附近，请点击到达", "已到達 \(nm) 附近，請點擊到達", "Near \(nm). Tap Arrived."), force: true)
        }
    }

    func updateGuide() {
        guard let rt = route, rt.coords.count >= 2, curLat != 0 || curLng != 0 else {
            updateStopDistance()
            return
        }
        guard let proj = NavGeo.project(lat: curLat, lng: curLng, route: rt) else { updateStopDistance(); return }
        remainingDist = max(0, rt.distance - proj.along)
        remainingMin = rt.distance > 0 ? rt.duration * (remainingDist / rt.distance) / 60.0 : 0
        let steps = rt.legs.flatMap { $0.steps }
        if steps.isEmpty {
            updateStopDistance()
        } else {
            var cum = 0.0
            var activeIdx = steps.count - 1
            for (i, s) in steps.enumerated() {
                let end = cum + s.distance
                if proj.along <= end + 5 {
                    activeIdx = i
                    break
                }
                cum = end
            }
            let s = steps[activeIdx]
            let end = cum + s.distance
            guideDist = max(0, end - proj.along)
            guideText = s.instruction
            updateLanes(step: s, along: proj.along, route: rt)
            if activeIdx != stepIdx {
                stepIdx = activeIdx
                if s.type != "depart" {
                    let dtxt = guideDist >= 1000 ? String(format: "%.1f 公里后", guideDist / 1000) : "\(Int(guideDist.rounded())) 米后"
                    let dtxtT = tr(dtxt, dtxt.replacingOccurrences(of: "公里后", with: "公里後").replacingOccurrences(of: "米后", with: "米後"), guideDist >= 1000 ? String(format: "in %.1f km, ", guideDist / 1000) : "in \(Int(guideDist.rounded())) m, ")
                    navSpeak(dtxtT + s.instruction, minGap: 2.0)
                } else {
                    navSpeak(s.instruction, minGap: 2.0)
                }
            }
        }
        // 偏航本地判定
        let wasOff = offRoute
        offRoute = proj.dist > rules.offRouteM
        if proj.dist > rules.offRouteM {
            if offRouteSince == nil { offRouteSince = Date() }
        } else {
            offRouteSince = nil
        }
        if offRoute && !wasOff {
            navSpeak(tr("已偏离路线", "已偏離路線", "Off route"))
        }
    }

    /// 车道级引导：从当前步骤的 intersections.lanes 里选前方最近的一组；无则清空
    private func updateLanes(step: SNavStep, along: Double, route rt: SNavRoute) {
        guard !step.laneSets.isEmpty else {
            if !activeLanes.isEmpty { activeLanes = []; activeLaneRec = []; activeLaneText = ""; lastLaneKey = "" }
            return
        }
        var best: SLaneSet? = nil
        var bestGap = Double.greatestFiniteMagnitude
        for ls in step.laneSets {
            guard let lp = NavGeo.project(lat: ls.lat, lng: ls.lng, route: rt) else { continue }
            let gap = lp.along - along
            if gap >= -25 && gap <= 320 && gap < bestGap {
                bestGap = gap
                best = ls
            }
        }
        guard let b = best else {
            if !activeLanes.isEmpty { activeLanes = []; activeLaneRec = []; activeLaneText = "" }
            return
        }
        let rec = laneRecommendations(lanes: b.lanes, modifier: step.modifier, type: step.type)
        if rec != activeLaneRec || b.lanes.count != activeLanes.count {
            activeLanes = b.lanes
            activeLaneRec = rec
            activeLaneText = laneShortText(b.lanes)
            let key = b.lanes.map { $0.indications.joined(separator: "+") }.joined(separator: "|") + "#\(rec)"
            if lastLaneKey != key {
                lastLaneKey = key
                if !rec.isEmpty && !concise {
                    navSpeak(tr("请按推荐车道行驶", "請按推薦車道行駛", "Use the recommended lane"), minGap: 3.0)
                }
            }
        }
    }

    private func laneRecommendations(lanes: [SLaneInfo], modifier: String, type: String) -> [Int] {
        let validIdx = lanes.indices.filter { lanes[$0].valid != false }
        let pool = validIdx.isEmpty ? Array(lanes.indices) : validIdx
        let m = modifier.lowercased()
        var wanted: [String] = []
        if type == "arrive" || m == "straight" || m == "straight" { wanted = ["straight"] }
        if m.contains("uturn") { wanted = ["uturn", "left"] }
        else if m.contains("slight left") { wanted = ["slight_left", "slight left", "left", "straight"] }
        else if m.contains("sharp left") || m == "left" { wanted = ["left", "slight_left", "sharp_left"] }
        else if m.contains("slight right") { wanted = ["slight_right", "slight right", "right", "straight"] }
        else if m.contains("sharp right") || m == "right" { wanted = ["right", "slight_right", "sharp_right"] }
        else if m == "straight" || m == "depart" || m == "continue" { wanted = ["straight"] }
        var matched: [Int] = []
        for w in wanted {
            for i in pool where lanes[i].indications.contains(w) && !matched.contains(i) {
                matched.append(i)
            }
            if !matched.isEmpty { break }
        }
        if matched.isEmpty { matched = pool }
        return matched.sorted()
    }

    private func laneShortText(_ lanes: [SLaneInfo]) -> String {
        lanes.map { l in
            l.indications.map { ind -> String in
                switch ind {
                case "left", "slight_left", "sharp_left": return "↰"
                case "right", "slight_right", "sharp_right": return "↱"
                case "uturn": return "↶"
                case "straight": return "↑"
                default: return "•"
                }
            }.joined()
        }.joined(separator: " ｜ ")
    }

    private func updateStopDistance() {
        guard let st = currentStop, curLat != 0 else { return }
        remainingDist = NavGeo.haversine(curLat, curLng, st.lat, st.lng)
        remainingMin = curSpeed > 1 ? (remainingDist / curSpeed) / 60.0 : 0
        let nm = st.name.isEmpty ? st.customerName : st.name
        guideText = tr("前往 \(nm)", "前往 \(nm)", "Head to \(nm)")
        guideDist = remainingDist
    }

    private func localOffRouteConfirmed() -> Bool {
        if let since = offRouteSince, Date().timeIntervalSince(since) * 1000 >= rules.offRouteConfirmMs { return true }
        guard let rt = route, curLat != 0 || curLng != 0, let proj = NavGeo.project(lat: curLat, lng: curLng, route: rt) else { return false }
        return proj.dist > rules.offRouteHardM
    }

    // MARK: - 主循环 tick（由 AppModel 每秒调用）

    func tick() {
        guard active else { return }
        let now = Date()
        if let lv = leave, lv.phase == "prompt", now >= lv.deadline, !standalone, !busyProgress {
            // 服务端离站倒计时到点：拉一次 progress 让服务端裁决（自动暂缓/继续提示）
            leave?.deadline = now.addingTimeInterval(3.0)
            sendProgress()
        }
        if curLat != 0 || curLng != 0 {
            if now.timeIntervalSince(lastProgressAt) >= 3.0 { sendProgress() }
            if !standalone, now.timeIntervalSince(lastCustomerAt) >= max(3.0, rules.customerPollMs / 1000.0) { pollCustomer() }
            if !standalone, now.timeIntervalSince(lastArrivalAt) >= 5.0 && rules.arrivalNoticeEnabled { arrivalTick() }
        }
        if now.timeIntervalSince(lastTrafficAt) >= 60.0 && rules.trafficEnabled { refreshTraffic() }
        if !standalone, now.timeIntervalSince(lastSessionSave) >= 20.0 { Task { await saveSession(force: false) } }
        if curSpeed > 0 && now.timeIntervalSince(lastSpeedSpeakAt) >= max(15.0, rules.speedVoiceIntervalMs / 1000.0) && curSpeed * 3.6 >= 30 {
            lastSpeedSpeakAt = now
            let kmh = Int((curSpeed * 3.6).rounded())
            navSpeak(tr("当前时速 \(kmh) 公里", "目前時速 \(kmh) 公里", "Current speed \(kmh) km/h"))
        }
    }

    // MARK: - nav/progress

    private func sendProgress() {
        guard let model = model, active, !standalone, !busyProgress else { return }
        busyProgress = true
        lastProgressAt = Date()
        let lat = curLat, lng = curLng, acc = curAcc, speed = curSpeed, heading = curHeading
        let walk = walkMode
        let localOff = localOffRouteConfirmed()
        Task { [weak self] in
            guard let self = self else { return }
            defer { self.busyProgress = false }
            let body: [String: Any] = [
                "lat": lat, "lng": lng, "accuracy": acc,
                "proofOpen": false, "walkMode": walk,
                "offRoute": localOff, "speedKmh": speed * 3.6, "heading": heading,
            ]
            do {
                let text = try await model.client.postRaw(path: "nav/progress", bodyJson: jsonString(body))
                if Task.isCancelled { return }
                let resp = parseJsonDict(text)
                self.applyProgress(resp, localOffConfirmed: localOff)
            } catch {
                if error.cStatus == 404 { self.serverNavSupported = false; return }
                if model.handleCommon(error) { return }
                if localOff && self.serverNavSupported == false { self.maybeReroute(localConfirmed: true) }
            }
        }
    }

    private func applyProgress(_ resp: [String: Any], localOffConfirmed: Bool) {
        if resp.isEmpty { return }
        if jBool(resp["done"]) {
            Task { await self.finish() }
            return
        }
        if resp["idx"] != nil {
            let serverIdx = jInt(resp["idx"])
            if serverIdx >= 0 && serverIdx < stops.count && serverIdx != idx {
                idx = serverIdx
                stepIdx = -1
                nearStop = false
                let nm = currentStop?.name ?? ""
                navSpeak(tr("当前站点：\(nm)", "目前站點：\(nm)", "Current stop: \(nm)"), force: true)
            }
        }
        if jBool(resp["hold"]), idx < stops.count, !stops[idx].hold {
            stops[idx].hold = true
        }
        if let ad = resp["autoDeferred"], !(ad is NSNull) {
            let s = ad is String ? jStr(ad) : "1"
            if !s.isEmpty && s != "0" && s.lowercased() != "false" {
                autoDeferredNote = tr("有站点已被自动暂缓，请查看路线页暂缓列表", "有站點已被自動暫緩，請查看路線頁暫緩列表", "A stop was auto-deferred. Check the deferred list on Route.")
            }
        }
        if jBool(resp["near"]) && !nearStop {
            nearStop = true
        }
        // 服务端离站状态（3.5.1 leave）：prompt 显示提示条，reason 交由界面自动打开未送达原因
        let lv = jDict(resp["leave"])
        if !lv.isEmpty && jBool(lv["active"]) {
            let phase = jStr(lv["phase"]).isEmpty ? "grace" : jStr(lv["phase"])
            let rem = jDbl(lv["remainingMs"])
            let oNo = jStr(lv["orderNo"]).isEmpty ? (currentStop?.orderNo ?? "") : jStr(lv["orderNo"])
            let sIdx = lv["idx"] != nil ? jInt(lv["idx"]) : idx
            let nv = SLeaveInfo(active: true, phase: phase, idx: sIdx, orderNo: oNo, remainingMs: rem, deadline: Date().addingTimeInterval(max(0, rem) / 1000.0))
            let firstPrompt = phase == "prompt" && (leave == nil || leave?.phase != "prompt" || leave?.orderNo != oNo || leave?.idx != sIdx)
            leave = nv
            if firstPrompt {
                navSpeak(tr("您还在当前站点吗？请选择返回站点或跳过", "您還在目前站點嗎？請選擇返回站點或略過", "Still at this stop? Return to the stop or skip it."), force: true)
            }
        } else if leave != nil {
            leave = nil
        }
        if let wps = resp["waypointGroups"] as? [Any], !wps.isEmpty {
            var gs: [SWaypointGroup] = []
            for item in wps {
                let g = jDict(item)
                let st = jInt(g["start"]), en = jInt(g["end"])
                if en < st { continue }
                gs.append(SWaypointGroup(id: st, start: st, end: en, count: max(1, jInt(g["count"])), lat: jDbl(g["lat"]), lng: jDbl(g["lng"])))
            }
            if !gs.isEmpty { waypointGroups = gs }
        }
        // 服务端偏航确认
        let off = jDict(resp["offRoute"])
        let serverConfirmed = jBool(off["confirmed"]) || jBool(resp["reroute"])
        if serverConfirmed || (localOffConfirmed && !serverNavSupported) {
            maybeReroute(localConfirmed: true)
        }
    }

    // MARK: - 偏航重算

    func maybeReroute(localConfirmed: Bool) {
        guard active, !rerouting else { return }
        let cooldown = max(3.0, rules.rerouteCooldownMs / 1000.0)
        if Date().timeIntervalSince(lastRerouteAt) < cooldown { return }
        Task { await replan(auto: true) }
    }

    func replan(auto: Bool = false, avoidEvents: [String] = []) async {
        guard let model = model, active, !rerouting else { return }
        if stops.isEmpty { return }
        rerouting = true
        defer { rerouting = false }
        let fix = model.freshFix(maxAge: 900)
        let sLat = curLat != 0 ? curLat : fix.lat
        let sLng = curLng != 0 ? curLng : fix.lng
        let remain = Array(stops[min(idx, stops.count - 1)...]).filter { !$0.hold }
        let remainStops = remain.isEmpty ? Array(stops[min(idx, stops.count - 1)...]) : remain
        guard let r = await fetchRoute(fromLat: sLat, fromLng: sLng, stops: remainStops, avoidEvents: avoidEvents) else {
            if !auto { navError = tr("重新规划失败，请稍后重试", "重新規劃失敗，請稍後重試", "Reroute failed. Try again.") }
            return
        }
        route = r
        routeRev += 1
        stepIdx = -1
        offRoute = false
        offRouteSince = nil
        lastRerouteAt = Date()
        updateGuide()
        navSpeak(tr("路线已重新规划", "路線已重新規劃", "Route recalculated"), force: true)
        if !standalone { await saveSession(force: true) }
    }

    func toggleWalkMode() {
        guard curSpeed * 3.6 <= rules.walkEnableMaxKmh || walkMode else {
            let kmh = Int((curSpeed * 3.6).rounded())
            navError = tr("当前时速 \(kmh) km/h，超过步行模式上限 \(Int(rules.walkEnableMaxKmh))，暂不能切换", "目前時速 \(kmh) km/h，超過步行模式上限 \(Int(rules.walkEnableMaxKmh))，暫不能切換", "Speed \(kmh) km/h exceeds walk-mode limit \(Int(rules.walkEnableMaxKmh)).")
            return
        }
        walkMode.toggle()
        navSpeak(walkMode ? tr("已切换步行模式", "已切換步行模式", "Walk mode on") : tr("已切换驾车模式", "已切換駕車模式", "Drive mode on"))
        if !standalone { Task { await saveSession(force: true) } }
    }

    // MARK: - 站点动作（到达 / 下一站 / 暂缓 / 恢复 / 回家）

    func markArrived() async -> (Bool, String) {
        guard let model = model, let st = currentStop else { return (false, "没有当前站点") }
        let r = await model.arrive(orderNo: st.orderNo)
        if r.0 {
            stops[idx].arrived = true
            if !standalone { _ = try? await model.client.postRaw(path: "nav/action", bodyJson: jsonString(["action": "arrived", "orderNo": st.orderNo])) }
            navSpeak(tr("已到达 \(st.name.isEmpty ? st.customerName : st.name)", "已到達 \(st.name.isEmpty ? st.customerName : st.name)", "Arrived at \(st.name.isEmpty ? st.customerName : st.name)"), force: true)
        }
        return r
    }

    func advance() async {
        guard active else { return }
        if idx + 1 < stops.count {
            idx += 1
            stepIdx = -1
            nearStop = false
            let st = stops[idx]
            navSpeak(tr("下一站：\(st.name.isEmpty ? st.customerName : st.name)", "下一站：\(st.name.isEmpty ? st.customerName : st.name)", "Next stop: \(st.name.isEmpty ? st.customerName : st.name)"), force: true)
            if !standalone {
                await syncStops()
                await saveSession(force: true)
            }
        } else {
            if standalone {
                stops[idx].arrived = true
                return
            }
            await finish()
        }
    }

    func holdCurrent() async {
        guard let model = model, let st = currentStop else { return }
        if standalone { navError = tr("单站导航不支持暂缓，请使用未送达记录原因", "單站導航不支援暫緩，請使用未送達記錄原因", "Single-stop navigation does not support hold; record a reason instead."); return }
        _ = try? await model.client.postRaw(path: "nav/action", bodyJson: jsonString(["action": "hold", "orderNo": st.orderNo]))
        stops[idx].hold = true
        navSpeak(tr("已暂缓当前站，稍后在路线页处理", "已暫緩目前站，稍後在路線頁處理", "Stop held. Handle it later on Route."), force: true)
        await syncStops()
        await advance()
    }

    func releaseHold(orderNo: String) async {
        guard let model = model else { return }
        _ = try? await model.client.postRaw(path: "nav/action", bodyJson: jsonString(["action": "release_hold", "orderNo": orderNo]))
        if let i = stops.firstIndex(where: { $0.orderNo == orderNo }) { stops[i].hold = false }
        await syncStops()
    }

    func appendHome() async -> (Bool, String) {
        guard let model = model else { return (false, "内部错误") }
        guard let h = model.bundle?.home, h.lat != 0 || h.lng != 0 else {
            return (false, tr("尚未设置家庭地址", "尚未設定家庭地址", "Home address is not set"))
        }
        do {
            _ = try await model.client.postRaw(path: "nav/action", bodyJson: jsonString(["action": "append_home", "lat": h.lat, "lng": h.lng]))
        } catch {
            if model.handleCommon(error) { return (false, error.cMessage) }
        }
        stops.append(SNavStop(
            id: "home",
            orderNo: "home",
            packageNo: "",
            name: tr("回家", "回家", "Home"),
            address: h.address,
            lat: h.lat,
            lng: h.lng,
            orderNos: [],
            customerName: "",
            hold: false,
            arrived: false
        ))
        await replan(auto: false)
        await syncStops()
        return (true, tr("已加入回家站点", "已加入回家站點", "Home stop added"))
    }

    // MARK: - nav/sync、nav/session

    func syncStops() async {
        guard let model = model, active, !standalone, serverNavSupported else { return }
        guard !stops.isEmpty else { return }
        let fromIdx = min(idx, stops.count - 1)
        let remainOrderNos = stops[fromIdx...].compactMap { $0.orderNo == "home" ? nil : $0.orderNo }
        let target = currentStop?.orderNo ?? ""
        let payload: [String: Any] = [
            "active": true,
            "mode": mode,
            "targetOrderNo": target,
            "stops": remainOrderNos,
        ]
        do {
            let text = try await model.client.postRaw(path: "nav/sync", bodyJson: jsonString(payload))
            if text.isEmpty { return }
        } catch {
            if error.cStatus == 404 { serverNavSupported = false; return }
            _ = model.handleCommon(error)
        }
    }

    func saveSession(force: Bool) async {
        guard let model = model, active, !standalone, serverNavSupported, !busySession else { return }
        busySession = true
        lastSessionSave = Date()
        defer { busySession = false }
        let state: [String: Any] = [
            "version": 1,
            "waveKey": waveKey,
            "mode": mode,
            "idx": idx,
            "walkMode": walkMode,
            "startedAt": startedISO,
            "orderNos": stops.map { $0.orderNo },
            "held": stops.filter { $0.hold }.map { $0.orderNo },
        ]
        let body: [String: Any] = ["active": true, "force": force, "state": state]
        do {
            _ = try await model.client.postRaw(path: "nav/session", bodyJson: jsonString(body))
        } catch {
            if error.cStatus == 404 { serverNavSupported = false; return }
            _ = model.handleCommon(error)
        }
    }

    /// 启动进入主界面后恢复服务端导航会话（冷启动/被系统回收后继续导航）
    func restoreIfNeeded() async {
        guard let model = model, !active, !resumeChecked else { return }
        resumeChecked = true
        guard serverNavSupported else { return }
        do {
            let text = try await model.client.getRaw(path: "nav/session", query: [:])
            let root = parseJsonDict(text)
            let sess = jDict(root["session"]).isEmpty ? root : jDict(root["session"])
            let isOn = jBool(sess["active"]) || jBool(root["active"])
            let state = jDict(sess["state"])
            let orderNos = jStrings(state["orderNos"])
            guard isOn, !orderNos.isEmpty else { return }
            var built: [SNavStop] = []
            for no in orderNos {
                if no == "home", let h = model.bundle?.home, (h.lat != 0 || h.lng != 0) {
                    built.append(SNavStop(id: "home", orderNo: "home", packageNo: "", name: tr("回家", "回家", "Home"), address: h.address, lat: h.lat, lng: h.lng, orderNos: [], customerName: ""))
                    continue
                }
                guard let card = model.cardForOrderNo(no), let (lat, lng) = coordsOf(card) else { continue }
                let pk = card.pkg
                built.append(SNavStop(
                    id: primaryNoOf(card),
                    orderNo: primaryNoOf(card),
                    packageNo: pk?.packageNo ?? card.rep.packageNo,
                    name: pk?.stopName.isEmpty == false ? (pk?.stopName ?? "") : card.rep.customerName,
                    address: pk?.stopAddress.isEmpty == false ? (pk?.stopAddress ?? "") : card.rep.fullAddress,
                    lat: lat, lng: lng,
                    orderNos: card.members.map { $0.orderNo },
                    customerName: card.rep.customerName
                ))
            }
            guard !built.isEmpty else { return }
            stops = built
            idx = max(0, min(jInt(state["idx"]), built.count - 1))
            waveKey = jStr(state["waveKey"])
            mode = jStr(state["mode"]).isEmpty ? "all" : jStr(state["mode"])
            walkMode = jBool(state["walkMode"])
            startedISO = jStr(state["startedAt"])
            active = true
            follow = true
            let fix = model.freshFix(maxAge: 900)
            curLat = fix.lat
            curLng = fix.lng
            lastFixAt = Date()
            if let r = await fetchRoute(fromLat: curLat, fromLng: curLng, stops: Array(stops[idx...])) {
                route = r
            } else {
                route = fallbackStraightRoute(fromLat: curLat, fromLng: curLng, stops: Array(stops[idx...]))
            }
            routeRev += 1
            stepIdx = -1
            updateGuide()
            groupStops()
            navSpeak(tr("已恢复上次导航，当前第 \(idx + 1) 站", "已恢復上次導航，目前第 \(idx + 1) 站", "Navigation restored at stop \(idx + 1)"), force: true)
        } catch {
            if error.cStatus == 404 { serverNavSupported = false; return }
            _ = model.handleCommon(error)
        }
    }

    // MARK: - 到站通知（arrival-notice sync → evaluate）

    private func arrivalTick() {
        guard let model = model, active, !standalone, !busyArrival, let st = currentStop, st.orderNo != "home", curLat != 0 || curLng != 0 else { return }
        busyArrival = true
        lastArrivalAt = Date()
        let orderNo = st.orderNo, orderNos = st.orderNos.isEmpty ? [st.orderNo] : st.orderNos
        let lat = curLat, lng = curLng, acc = curAcc, name = st.customerName.isEmpty ? st.name : st.customerName
        Task { [weak self] in
            guard let self = self else { return }
            defer { self.busyArrival = false }
            let syncBody: [String: Any] = ["orderNo": orderNo, "orderNos": orderNos, "lat": lat, "lng": lng, "accuracy": acc, "active": true]
            do {
                let stext = try await model.client.postRaw(path: "arrival-notice/sync", bodyJson: jsonString(syncBody))
                let sres = parseJsonDict(stext)
                let eval = jDict(sres["evaluate"])
                let needEval = jBool(sres["needEvaluate"]) || !eval.isEmpty
                if needEval {
                    var ebody: [String: Any] = ["orderNo": orderNo, "orderNos": orderNos, "lat": lat, "lng": lng, "accuracy": acc]
                    for (k, v) in eval { ebody[k] = v }
                    let etext = try await model.client.postRaw(path: "arrival-notice/evaluate", bodyJson: jsonString(ebody))
                    let eres = parseJsonDict(etext)
                    let sess = jDict(eres["session"])
                    let trigger = jBool(eres["trigger"])
                    if trigger || !sess.isEmpty {
                        self.applyArrival(sess, announce: jStr(eres["announce"]), fallbackName: name, orderNo: orderNo)
                    }
                } else if let cur = sres["current"] as? [String: Any] {
                    let sess = jDict(cur["session"]).isEmpty ? cur : jDict(cur["session"])
                    if !sess.isEmpty {
                        self.applyArrival(sess, announce: jStr(sres["announce"]), fallbackName: name, orderNo: orderNo)
                    }
                }
            } catch {
                if error.cStatus == 404 { self.serverNavSupported = self.serverNavSupported }
                _ = model.handleCommon(error)
            }
        }
    }

    private func applyArrival(_ session: [String: Any], announce: String, fallbackName: String, orderNo: String) {
        let ctx = jDict(session["context"])
        let nm = jStr(ctx["name"]).isEmpty ? fallbackName : jStr(ctx["name"])
        let sid = jStr(session["id"]).isEmpty ? jStr(session["sessionId"]) : jStr(session["id"])
        let answered = jBool(session["answered"]) || jBool(session["connected"]) || jStr(session["status"]) == "answered" || jStr(session["state"]) == "answered"
        let rawStatus = jStr(session["status"]).isEmpty ? jStr(session["state"]) : jStr(session["status"])
        let choice = jStr(session["choice"])
        let stopNo = max(1, jInt(ctx["stopNo"]))
        let itemCount = max(1, jInt(ctx["count"]))
        let hasRec = jBool(session["hasRecording"])
        let isFinal = jBool(session["final"]) || rawStatus == "completed" || rawStatus == "ended" || rawStatus == "failed" || rawStatus == "no_answer" || rawStatus == "declined" || (rawStatus == "choice" && !choice.isEmpty)
        let stopLabel = tr("第 \(stopNo) 站 ", "第 \(stopNo) 站 ", "Stop \(stopNo) ") + nm + (itemCount > 1 ? tr("（\(itemCount)件）", "（\(itemCount)件）", " (\(itemCount) items)") : "")
        var statusText: String
        if rawStatus == "choice" || !choice.isEmpty {
            if choice == "1" { statusText = tr("\(stopLabel) · 方便路边接货", "\(stopLabel) · 方便路邊接貨", "\(stopLabel) · roadside pickup") }
            else if choice == "2" { statusText = tr("\(stopLabel) · 需几分钟", "\(stopLabel) · 需幾分鐘", "\(stopLabel) · a few minutes") }
            else if choice == "3" || !choice.isEmpty { statusText = tr("\(stopLabel) · 现在不便接货", "\(stopLabel) · 現在不便接貨", "\(stopLabel) · cannot receive now") }
            else { statusText = tr("正在通知客户…", "正在通知客戶…", "Contacting customer…") }
        } else if rawStatus == "no_answer" {
            statusText = tr("\(stopLabel) · 未接听/未选", "\(stopLabel) · 未接聽/未選", "\(stopLabel) · no answer / no choice")
        } else if rawStatus == "failed" || rawStatus == "declined" {
            statusText = tr("\(stopLabel) · 未通知到", "\(stopLabel) · 未通知到", "\(stopLabel) · not notified")
        } else if answered || rawStatus == "answered" || rawStatus == "completed" || rawStatus == "ended" {
            statusText = tr("\(stopLabel) · 已接听", "\(stopLabel) · 已接聽", "\(stopLabel) · answered")
        } else {
            statusText = tr("\(stopLabel) · 正在通知…", "\(stopLabel) · 正在通知…", "\(stopLabel) · contacting…")
        }
        let text = announce.isEmpty ? statusText : statusText + " · " + announce
        let info = SArrivalNoticeInfo(orderNo: orderNo, customerName: nm, status: rawStatus.isEmpty ? (answered ? "answered" : "") : rawStatus, text: text, sessionId: sid, at: Date(), hasRecording: hasRec, choice: choice, stopNo: stopNo, itemCount: itemCount, isFinal: isFinal)
        arrivalInfo = info
        if sid.isEmpty {
            arrivalNotices = [info]
        } else if let i = arrivalNotices.firstIndex(where: { $0.sessionId == sid || $0.orderNo == orderNo }) {
            arrivalNotices[i] = info
        } else {
            arrivalNotices.insert(info, at: 0)
            if arrivalNotices.count > 3 { arrivalNotices = Array(arrivalNotices.prefix(3)) }
        }
        if !sid.isEmpty, !arrivalSeen.contains(sid) {
            arrivalSeen.insert(sid)
            if !announce.isEmpty {
                navSpeak(announce, force: true)
            }
        }
    }

    // MARK: - 客户实时位置（customer-locations）

    private func pollCustomer() {
        guard let model = model, active, !busyCustomer, idx < stops.count else { return }
        busyCustomer = true
        lastCustomerAt = Date()
        var nos: [String] = []
        for st in stops[idx..<min(idx + 10, stops.count)] {
            for no in (st.orderNos.isEmpty ? [st.orderNo] : st.orderNos) where no != "home" && !nos.contains(no) {
                nos.append(no)
            }
        }
        if nos.isEmpty { busyCustomer = false; return }
        let query = ["orderNos": nos.prefix(40).joined(separator: ",")]
        Task { [weak self] in
            guard let self = self else { return }
            defer { self.busyCustomer = false }
            do {
                let text = try await model.client.getRaw(path: "customer-locations", query: query)
                let d = parseJsonDict(text)
                let primary = jDict(d["primary"])
                var list: [[String: Any]] = []
                if !primary.isEmpty { list.append(primary) }
                for it in jArr(d["items"]) { list.append(jDict(it)) }
                var picked: SNavCustomer? = nil
                for it in list {
                    if it["expired"] != nil && jBool(it["expired"]) { continue }
                    if it["active"] != nil && !jBool(it["active"]) { continue }
                    let la = jDbl(it["lat"]), ln = jDbl(it["lng"])
                    if la == 0 && ln == 0 { continue }
                    picked = SNavCustomer(orderNo: jStr(it["orderNo"]), lat: la, lng: ln, accuracy: jDbl(it["accuracy"]), heading: jDbl(it["heading"]), updatedAt: jStr(it["updatedAt"]))
                    break
                }
                if let p = picked {
                    self.customer = p
                } else if let cur = self.customer, let st = self.currentStop, !st.orderNos.contains(cur.orderNo), cur.orderNo != st.orderNo {
                    self.customer = nil
                } else if list.isEmpty {
                    self.customer = nil
                }
            } catch {
                if error.cStatus == 404 { return }
                _ = model.handleCommon(error)
            }
        }
    }

    // MARK: - 交通事件（traffic/events + traffic/plan annotate）

    func refreshTraffic() {
        guard let model = model, active, rules.trafficEnabled, !busyTraffic, let rt = route, rt.coords.count >= 2 else { return }
        busyTraffic = true
        lastTrafficAt = Date()
        var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0
        for c in rt.coords {
            minLat = min(minLat, c.lat); maxLat = max(maxLat, c.lat)
            minLng = min(minLng, c.lng); maxLng = max(maxLng, c.lng)
        }
        let bbox = "\(minLng),\(minLat),\(maxLng),\(maxLat)"
        let coordsArr = rt.coords.map { [$0.lng, $0.lat] as [Double] }
        Task { [weak self] in
            guard let self = self else { return }
            defer { self.busyTraffic = false }
            do {
                let text = try await model.client.getRaw(path: "traffic/events", query: ["bbox": bbox])
                let d = parseJsonDict(text)
                let raw = jArr(d["events"])
                var evs: [STrafficEvent] = []
                for item in raw {
                    let e = jDict(item)
                    let loc = jDict(e["location"])
                    let pt = jArr(e["point"])
                    var la = jDbl(e["lat"]), ln = jDbl(e["lng"])
                    if la == 0 && ln == 0 { la = jDbl(loc["lat"]); ln = jDbl(loc["lng"]) }
                    if la == 0 && ln == 0 && pt.count >= 2 { ln = jDbl(pt[0]); la = jDbl(pt[1]) }
                    if la == 0 && ln == 0 { continue }
                    evs.append(STrafficEvent(
                        id: jStr(e["id"]).isEmpty ? "\(evs.count)" : jStr(e["id"]),
                        type: jStr(e["type"]).isEmpty ? jStr(e["eventType"]) : jStr(e["type"]),
                        severity: jInt(e["severity"]),
                        lat: la, lng: ln,
                        title: jStr(e["title"]).isEmpty ? jStr(e["name"]) : jStr(e["title"]),
                        road: jStr(e["road"]).isEmpty ? jStr(jDict(e["road"] ?? [:])["name"]) : jStr(e["road"]),
                        desc: jStr(e["description"]).isEmpty ? (jStr(e["detail"]).isEmpty ? jStr(e["message"]) : jStr(e["detail"])) : jStr(e["description"]),
                        source: jStr(e["source"]).isEmpty ? jStr(e["provider"]) : jStr(e["source"]),
                        onRoute: false
                    ))
                }
                // 本地标注：离路线 30 米内视为在路线上
                var marked: [STrafficEvent] = []
                for var e in evs {
                    if let pj = NavGeo.project(lat: e.lat, lng: e.lng, route: rt), pj.dist <= 30 { e.onRoute = true }
                    marked.append(e)
                }
                self.trafficEvents = marked
                self.trafficDetail = marked.filter { $0.onRoute }.sorted { $0.severity > $1.severity }
                if evs.isEmpty { self.trafficOnRoute = 0; return }
                // 本地先算一次（离路线 30 米内视为在路线上）
                var localCount = 0
                for e in evs {
                    if let pj = NavGeo.project(lat: e.lat, lng: e.lng, route: rt), pj.dist <= 30 { localCount += 1 }
                }
                self.trafficOnRoute = localCount
                // traffic/plan annotate（服务端标注）
                let body: [String: Any] = ["action": "annotate", "events": raw, "coords": coordsArr, "bufferM": 25]
                if let ptext = try? await model.client.postRaw(path: "traffic/plan", bodyJson: jsonString(body)) {
                    let pd = parseJsonDict(ptext)
                    for k in ["onRouteCount", "matched", "onRoute", "count"] {
                        if let v = pd[k] {
                            if let arr = v as? [Any] { self.trafficOnRoute = arr.count; break }
                            if let n = v as? NSNumber, n.intValue >= 0 { self.trafficOnRoute = n.intValue; break }
                        }
                    }
                }
            } catch {
                if error.cStatus == 404 { return }
                _ = model.handleCommon(error)
            }
        }
    }

    func avoidEvent(_ id: String) async {
        let others = trafficEvents.filter { $0.onRoute && $0.id != id }.map { $0.id }
        await replan(auto: false, avoidEvents: others + [id])
    }

    func avoidTrafficAndReplan() async {
        let ids = trafficEvents.filter { e in
            guard let rt = route else { return false }
            if let pj = NavGeo.project(lat: e.lat, lng: e.lng, route: rt) { return pj.dist <= 40 }
            return false
        }.map { $0.id }
        await replan(auto: false, avoidEvents: ids)
    }

    // MARK: - 路线请求 / 坐标工具

    func fetchRoute(fromLat: Double, fromLng: Double, stops: [SNavStop], avoidEvents: [String] = []) async -> SNavRoute? {
        guard let model = model else { return nil }
        var body: [String: Any] = [
            "start": ["lat": fromLat, "lng": fromLng],
            "stops": stops.map { ["lat": $0.lat, "lng": $0.lng] },
            "steps": true,
            "overview": "full",
            "alternatives": false,
            "avoidHighway": avoidHighway,
            "avoidToll": avoidToll,
        ]
        if !avoidEvents.isEmpty { body["avoidEvents"] = avoidEvents }
        do {
            let text = try await model.client.postRaw(path: "nav/route", bodyJson: jsonString(body))
            let root = parseJsonDict(text)
            if jBool(root["ok"]) == false { return nil }
            if let r = NavGeo.parseRoute(root) { return r }
            if let r = NavGeo.parseRoute(jDict(root["result"])) { return r }
            return nil
        } catch {
            if error.cStatus == 404 { serverNavSupported = false; return nil }
            _ = model.handleCommon(error)
            return nil
        }
    }

    private func fallbackStraightRoute(fromLat: Double, fromLng: Double, stops: [SNavStop]) -> SNavRoute? {
        var cs: [SNavLatLng] = [SNavLatLng(lat: fromLat, lng: fromLng)]
        for s in stops { cs.append(SNavLatLng(lat: s.lat, lng: s.lng)) }
        if cs.count < 2 { return nil }
        var steps: [SNavStep] = []
        var dist = 0.0
        for i in 1..<cs.count {
            let d = NavGeo.haversine(cs[i - 1].lat, cs[i - 1].lng, cs[i].lat, cs[i].lng)
            dist += d
            let idxNo = min(i - 1, stops.count - 1)
            let nm = idxNo >= 0 ? stops[idxNo].name : ""
            steps.append(SNavStep(distance: d, duration: d / 10.0, name: nm, type: "continue", modifier: "straight", instruction: tr("前往 \(nm)", "前往 \(nm)", "Head to \(nm)"), laneSets: []))
        }
        let leg = SNavLeg(distance: dist, duration: dist / 10.0, steps: steps)
        return SNavRoute(coords: cs, legs: [leg], distance: dist, duration: dist / 10.0)
    }

    private func coordsOf(_ card: STaskCard) -> (Double, Double)? {
        if let p = card.pkg, p.stopLat != 0 || p.stopLng != 0 { return (p.stopLat, p.stopLng) }
        var lat = 0.0, lng = 0.0
        for m in card.members where m.destLat != 0 || m.destLng != 0 {
            lat = m.destLat; lng = m.destLng
            break
        }
        if lat == 0 && lng == 0 { return nil }
        return (lat, lng)
    }

    private func primaryNoOf(_ card: STaskCard) -> String {
        if let pk = card.pkg, !pk.primaryOrderNo.isEmpty { return pk.primaryOrderNo }
        return card.rep.orderNo
    }

    // MARK: - 地图标注

    var mapPins: [MapStopPin] {
        var out: [MapStopPin] = []
        for (i, s) in stops.enumerated() {
            if s.lat == 0 && s.lng == 0 { continue }
            let kind: String
            if i == idx { kind = "current" }
            else if i < idx || s.arrived { kind = "done" }
            else if s.hold { kind = "hold" }
            else { kind = "stop" }
            out.append(MapStopPin(id: s.id, lat: s.lat, lng: s.lng, glyph: "\(i + 1)", kind: kind))
        }
        if let c = customer {
            out.append(MapStopPin(id: "cust-\(c.orderNo)", lat: c.lat, lng: c.lng, glyph: "客", kind: "customer"))
        }
        for e in trafficEvents {
            out.append(MapStopPin(id: "tr-\(e.id)", lat: e.lat, lng: e.lng, glyph: "!", kind: "traffic"))
        }
        return out
    }

    var courierPoint: SNavLatLng? {
        if curLat == 0 && curLng == 0 { return nil }
        return SNavLatLng(lat: curLat, lng: curLng)
    }

    var stopSummary: String {
        if stops.isEmpty { return "" }
        let km = String(format: "%.1f", remainingDist / 1000.0)
        let mn = "\(Int(remainingMin.rounded()))"
        return tr("剩余 \(km) km · 约 \(mn) 分钟 · \(idx + 1)/\(stops.count) 站", "剩餘 \(km) km · 約 \(mn) 分鐘 · \(idx + 1)/\(stops.count) 站", "\(km) km left · ~\(mn) min · \(idx + 1)/\(stops.count) stops")
    }

    func resetResumeFlag() {
        resumeChecked = false
    }
}
