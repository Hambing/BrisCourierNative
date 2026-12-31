import Foundation
import CoreLocation

// MARK: - 服务端运行规则（/api/courier/rules）

struct SRules {
    var warehouseLat: Double = 0
    var warehouseLng: Double = 0
    var warehouseAddress: String = ""
    var hasWarehouse: Bool = false

    var selfClaimEnabled: Bool? = nil

    var locationEnabled: Bool = true
    var uploadIntervalMs: Double = 15000
    var locationQueueMax: Int = 400
    var locationRetryBaseMs: Double = 3000

    var navEnabled: Bool = true
    var offRouteM: Double = 35
    var offRouteHardM: Double = 60
    var offRouteConfirmMs: Double = 4000
    var rerouteCooldownMs: Double = 8000
    var walkEnableMaxKmh: Double = 25
    var speedVoiceIntervalMs: Double = 60000
    var customerPollMs: Double = 8000
    var arriveNearM: Double = 80
    var leaveAutoMs: Double = 8000
    var undeliveredQueueMax: Int = 10
    var proofQueueMax: Int = 20
    var trafficEnabled: Bool = true
    var arrivalNoticeEnabled: Bool = true
    var arrivalLeadMinutes: Double = 3

    static let fallback = SRules()

    init() {}

    init(raw root: [String: Any]) {
        let wh = jDict(root["warehouse"])
        if jDbl(wh["lat"]) != 0 || jDbl(wh["lng"]) != 0 {
            warehouseLat = jDbl(wh["lat"])
            warehouseLng = jDbl(wh["lng"])
            warehouseAddress = jStr(wh["address"])
            hasWarehouse = true
        }
        let disp = jDict(root["dispatch"])
        if disp["allowCourierSelfClaim"] != nil {
            selfClaimEnabled = jBool(disp["allowCourierSelfClaim"])
        }

        let loc = jDict(root["location"])
        if !loc.isEmpty {
            if loc["enabled"] != nil { locationEnabled = jBool(loc["enabled"]) }
            let ms = jDbl(loc["uploadIntervalMs"])
            if ms > 0 { uploadIntervalMs = ms }
            let qm = jInt(loc["queueMax"])
            if qm > 0 { locationQueueMax = qm }
            let rb = jDbl(loc["retryBaseMs"])
            if rb > 0 { locationRetryBaseMs = rb }
        }

        let np = jDict(root["navPolicy"])
        if !np.isEmpty {
            if np["enabled"] != nil { navEnabled = jBool(np["enabled"]) }
            let offM = jDbl(np["offRouteM"]); if offM > 0 { offRouteM = offM }
            let hardM = jDbl(np["offRouteHardM"]); if hardM > 0 { offRouteHardM = hardM }
            let cms = jDbl(np["offRouteConfirmMs"]); if cms > 0 { offRouteConfirmMs = cms }
            let rc = jDbl(np["rerouteCooldownMs"]); if rc > 0 { rerouteCooldownMs = rc }
            let wm = jDbl(np["walkEnableMaxKmh"]); if wm > 0 { walkEnableMaxKmh = wm }
            let svi = jDbl(np["speedVoiceIntervalMs"]); if svi > 0 { speedVoiceIntervalMs = svi }
            let cp = jDbl(np["customerPollMs"]); if cp > 0 { customerPollMs = cp }
            let an = jDbl(np["arriveNearM"]); if an > 0 { arriveNearM = an }
            let la = jDbl(np["leaveAutoMs"]); if la > 0 { leaveAutoMs = la }
            let uq = jInt(np["undeliveredQueueMax"]); if uq > 0 { undeliveredQueueMax = uq }
            let pq = jInt(np["proofQueueMax"]); if pq > 0 { proofQueueMax = pq }
            let te = jDbl(np["trafficNearM"]); _ = te
        }
        let tr = jDict(root["traffic"])
        if !tr.isEmpty, tr["enabled"] != nil { trafficEnabled = jBool(tr["enabled"]) }
        let ar = jDict(root["arrivalNotice"])
        if !ar.isEmpty {
            if ar["enabled"] != nil { arrivalNoticeEnabled = jBool(ar["enabled"]) }
            let lm = jDbl(ar["leadMinutes"]); if lm > 0 { arrivalLeadMinutes = lm }
        }
    }
}

// MARK: - 导航路线（nav/route 返回 OSRM 兼容结构）

struct SNavLatLng {
    let lat: Double
    let lng: Double
}

struct SLaneInfo {
    let indications: [String]
    let valid: Bool?
}

struct SLaneSet {
    let lat: Double
    let lng: Double
    let lanes: [SLaneInfo]
}

struct SNavStep {
    let distance: Double
    let duration: Double
    let name: String
    let type: String
    let modifier: String
    let instruction: String
    let laneSets: [SLaneSet]
}

struct SNavLeg {
    let distance: Double
    let duration: Double
    let steps: [SNavStep]
}

struct SNavRoute {
    let coords: [SNavLatLng]
    let legs: [SNavLeg]
    let distance: Double
    let duration: Double

    /// 累计沿路距离采样（与 coords 对齐）
    var cumulative: [Double] {
        var out: [Double] = []
        var acc = 0.0
        for i in 0..<coords.count {
            if i > 0 { acc += NavGeo.haversine(coords[i - 1].lat, coords[i - 1].lng, coords[i].lat, coords[i].lng) }
            out.append(acc)
        }
        return out
    }
}

enum NavGeo {
    static func haversine(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let r = 6371000.0
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180
        let dl = (lng2 - lng1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// 点到折线最近距离（米）与沿线累计里程（米）
    static func project(lat: Double, lng: Double, route: SNavRoute) -> (dist: Double, along: Double)? {
        let cs = route.coords
        if cs.count < 2 { return nil }
        let cum = route.cumulative
        let cosLat = cos(lat * .pi / 180)
        let mx = 111_320.0 * cosLat
        let my = 110_540.0
        let px = lng * mx, py = lat * my
        var best = Double.greatestFiniteMagnitude
        var bestAlong = 0.0
        for i in 0..<(cs.count - 1) {
            let ax = cs[i].lng * mx, ay = cs[i].lat * my
            let bx = cs[i + 1].lng * mx, by = cs[i + 1].lat * my
            let dx = bx - ax, dy = by - ay
            let len2 = dx * dx + dy * dy
            var t = len2 > 0 ? ((px - ax) * dx + (py - ay) * dy) / len2 : 0
            t = max(0, min(1, t))
            let cx = ax + t * dx, cy = ay + t * dy
            let d = hypot(px - cx, py - cy)
            if d < best {
                best = d
                bestAlong = cum[i] + t * (cum[i + 1] - cum[i])
            }
        }
        return (best, bestAlong)
    }

    static func instruction(type: String, modifier: String, name: String) -> String {
        let road = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let roadSuffix = road.isEmpty ? "" : tr("进入 \(road)", "進入 \(road)", "onto \(road)")
        switch type {
        case "depart":
            return tr("出发", "出發", "Depart")
        case "arrive":
            return tr("到达目的地", "到達目的地", "Arrive at destination")
        case "roundabout", "rotary":
            return road.isEmpty ? tr("进入环岛", "進入圓環", "Enter roundabout") : tr("进入环岛", "進入圓環", "Enter roundabout")
        case "merge":
            return tr("汇入", "匯入", "Merge") + (road.isEmpty ? "" : " " + roadSuffix)
        case "fork":
            return modifier.contains("left") ? tr("靠左行驶", "靠左行駛", "Keep left") : tr("靠右行驶", "靠右行駛", "Keep right")
        case "on ramp":
            return tr("驶入匝道", "駛入匝道", "Take the ramp") + (road.isEmpty ? "" : " " + roadSuffix)
        case "off ramp":
            return tr("驶出匝道", "駛出匝道", "Take the exit") + (road.isEmpty ? "" : " " + roadSuffix)
        case "end of road":
            return (modifier.contains("left") ? tr("道路尽头左转", "道路盡頭左轉", "Turn left at the end") : tr("道路尽头右转", "道路盡頭右轉", "Turn right at the end"))
        case "continue", "new name":
            return tr("继续直行", "繼續直行", "Continue") + (road.isEmpty ? "" : " " + roadSuffix)
        default:
            break
        }
        var act: String
        if modifier.contains("uturn") { act = tr("掉头", "掉頭", "Make a U-turn") }
        else if modifier.contains("sharp left") { act = tr("急左转", "急左轉", "Sharp left") }
        else if modifier.contains("sharp right") { act = tr("急右转", "急右轉", "Sharp right") }
        else if modifier.contains("slight left") { act = tr("稍向左转", "稍向左轉", "Slight left") }
        else if modifier.contains("slight right") { act = tr("稍向右转", "稍向右轉", "Slight right") }
        else if modifier.contains("left") { act = tr("左转", "左轉", "Turn left") }
        else if modifier.contains("right") { act = tr("右转", "右轉", "Turn right") }
        else { act = tr("直行", "直行", "Go straight") }
        return road.isEmpty ? act : act + " " + roadSuffix
    }

    static func parseRoute(_ root: [String: Any]) -> SNavRoute? {
        var r = root
        if jArr(r["routes"]).isEmpty {
            let inner = jDict(r["route"])
            if !jArr(inner["routes"]).isEmpty { r = inner }
            else if inner["geometry"] != nil { r = ["routes": [inner]] }
        }
        guard let first = jArr(r["routes"]).first else { return nil }
        let rt = jDict(first)
        let geom = jDict(rt["geometry"])
        var coords: [SNavLatLng] = []
        for pair in jArr(geom["coordinates"]) {
            let arr = jArr(pair)
            if arr.count >= 2 {
                let lng = jDbl(arr[0]), lat = jDbl(arr[1])
                if lat != 0 || lng != 0 { coords.append(SNavLatLng(lat: lat, lng: lng)) }
            }
        }
        // 兼容 {lat,lng} 数组
        if coords.isEmpty {
            for item in jArr(geom["coordinates"]) {
                let d = jDict(item)
                if d["lat"] != nil {
                    coords.append(SNavLatLng(lat: jDbl(d["lat"]), lng: jDbl(d["lng"])))
                }
            }
        }
        var legs: [SNavLeg] = []
        for lg in jArr(rt["legs"]) {
            let ld = jDict(lg)
            var steps: [SNavStep] = []
            for st in jArr(ld["steps"]) {
                let sd = jDict(st)
                let man = jDict(sd["maneuver"])
                let type = jStr(man["type"])
                let modifier = jStr(man["modifier"])
                let name = jStr(sd["name"])
                var laneSets: [SLaneSet] = []
                for intItem in jArr(sd["intersections"]) {
                    let it = jDict(intItem)
                    let loc = jArr(it["location"])
                    guard loc.count >= 2 else { continue }
                    let lng = jDbl(loc[0]), lat = jDbl(loc[1])
                    if lat == 0 && lng == 0 { continue }
                    var lanes: [SLaneInfo] = []
                    for laneItem in jArr(it["lanes"]) {
                        let l = jDict(laneItem)
                        let inds = jStrings(l["indications"]).map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        if inds.isEmpty { continue }
                        let valid: Bool? = l["valid"] == nil ? nil : jBool(l["valid"])
                        lanes.append(SLaneInfo(indications: inds, valid: valid))
                    }
                    if !lanes.isEmpty { laneSets.append(SLaneSet(lat: lat, lng: lng, lanes: lanes)) }
                }
                steps.append(SNavStep(
                    distance: jDbl(sd["distance"]),
                    duration: jDbl(sd["duration"]),
                    name: name,
                    type: type,
                    modifier: modifier,
                    instruction: instruction(type: type, modifier: modifier, name: name),
                    laneSets: laneSets
                ))
            }
            if !steps.isEmpty {
                legs.append(SNavLeg(distance: jDbl(ld["distance"]), duration: jDbl(ld["duration"]), steps: steps))
            }
        }
        let dist = jDbl(rt["distance"]) > 0 ? jDbl(rt["distance"]) : legs.reduce(0) { $0 + $1.distance }
        let dur = jDbl(rt["duration"]) > 0 ? jDbl(rt["duration"]) : legs.reduce(0) { $0 + $1.duration }
        if coords.isEmpty { return nil }
        return SNavRoute(coords: coords, legs: legs, distance: dist, duration: dur)
    }
}

// MARK: - 导航配套模型

struct SNavStop: Identifiable, Equatable {
    let id: String
    let orderNo: String
    let packageNo: String
    let name: String
    let address: String
    let lat: Double
    let lng: Double
    let orderNos: [String]
    let customerName: String
    var phone: String = ""
    var hold: Bool = false
    var arrived: Bool = false
}

struct SNavCustomer {
    let orderNo: String
    let lat: Double
    let lng: Double
    let accuracy: Double
    let heading: Double
    let updatedAt: String
}

struct STrafficEvent: Identifiable {
    let id: String
    let type: String
    let severity: Int
    let lat: Double
    let lng: Double
    let title: String
    let road: String
    var desc: String = ""
    var source: String = ""
    var onRoute: Bool = false
}

struct SArrivalNoticeInfo: Equatable {
    var orderNo: String = ""
    var customerName: String = ""
    var status: String = ""
    var text: String = ""
    var sessionId: String = ""
    var at: Date = Date()
    var hasRecording: Bool = false
    var choice: String = ""
    var stopNo: Int = 1
    var itemCount: Int = 1
    var isFinal: Bool = false
}

struct SLeaveInfo: Equatable {
    var active: Bool = false
    var phase: String = ""
    var idx: Int = 0
    var orderNo: String = ""
    var remainingMs: Double = 0
    var deadline: Date = Date()
}

struct SWaypointGroup: Identifiable, Equatable {
    let id: Int
    let start: Int
    let end: Int
    let count: Int
    let lat: Double
    let lng: Double
}

// MARK: - 导航引擎（AppModel 单例持有）

final class NavPrefs {
    static let key = "bris_nav_last"
}
