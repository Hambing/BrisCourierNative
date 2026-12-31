import Foundation

// MARK: - 宽容 JSON 取值（服务端 bundle 字段可能是数字/字符串/布尔混用）

func jDict(_ any: Any?) -> [String: Any] { any as? [String: Any] ?? [:] }
func jArr(_ any: Any?) -> [Any] { any as? [Any] ?? [] }
func jStr(_ any: Any?) -> String {
    if let s = any as? String { return s }
    if let n = any as? NSNumber { return n.stringValue }
    return ""
}
func jDbl(_ any: Any?) -> Double {
    if let n = any as? NSNumber { return n.doubleValue }
    if let s = any as? String { return Double(s) ?? 0 }
    return 0
}
func jInt(_ any: Any?) -> Int { Int(jDbl(any)) }
func jBool(_ any: Any?) -> Bool {
    if let b = any as? Bool { return b }
    if let n = any as? NSNumber { return n.boolValue }
    if let s = any as? String { return s == "1" || s.lowercased() == "true" }
    return false
}
func jStrings(_ any: Any?) -> [String] { jArr(any).map { jStr($0) }.filter { !$0.isEmpty } }

// MARK: - 币种（B10）

enum Money {
    static let symbols: [String: String] = [
        "AUD": "A$", "USD": "US$", "NZD": "NZ$", "CAD": "C$", "HKD": "HK$",
        "SGD": "S$", "GBP": "£", "EUR": "€", "JPY": "¥", "CNY": "¥",
    ]
    static func code(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch s {
        case "A$", "AU$", "AUD$": return "AUD"
        case "US$", "USD$", "U$": return "USD"
        case "NZ$": return "NZD"
        case "CA$": return "CAD"
        case "HK$": return "HKD"
        case "S$": return "SGD"
        case "€": return "EUR"
        case "£": return "GBP"
        case "¥", "￥": return "CNY"
        default: return s.count == 3 ? s : ""
        }
    }
    static func fmt(_ amount: Double, _ currency: String, fallback: String = "AUD") -> String {
        var c = code(currency)
        if c.isEmpty { c = code(fallback) }
        if c.isEmpty { c = "AUD" }
        let sym = symbols[c] ?? (c + " ")
        return sym + String(format: "%.2f", amount)
    }
}

/// ISO 时间 → "yyyy-MM-dd HH:mm" 本地简要展示
func shortTime(_ iso: String) -> String {
    let s = iso.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return "" }
    let t = s.replacingOccurrences(of: "T", with: " ")
    return String(t.prefix(16))
}

/// ISO8601 解析（兼容带/不带小数秒）
func parseIsoDate(_ iso: String) -> Date? {
    let s = iso.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }
    let f1 = ISO8601DateFormatter()
    f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f1.date(from: s) { return d }
    let f2 = ISO8601DateFormatter()
    f2.formatOptions = [.withInternetDateTime]
    if let d = f2.date(from: s) { return d }
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.timeZone = TimeZone(identifier: "UTC")
    for p in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
        df.dateFormat = p
        if let d = df.date(from: s) { return d }
    }
    return nil
}

// MARK: - 订单

struct SOrder {
    let orderNo: String
    let packageNo: String
    let status: String
    let customerName: String
    let phone: String
    let address: String
    let suburb: String
    let stateName: String
    let postcode: String
    let payMethod: String
    let currency: String
    let total: Double
    let isCash: Bool
    let isPriority: Bool
    let isDeferred: Bool
    let isRedeliveryReady: Bool
    let isFuture: Bool
    let isHistoric: Bool
    let note: String
    let timeSlot: String
    let deliveryMethod: String
    let createdAt: String
    let deliveredAt: String
    let deliveryDate: String
    let waveLabel: String
    let promiseText: String
    let scheduleText: String
    let tier: String
    let deferReason: String
    let deferredAt: String
    let destLat: Double
    let destLng: Double
    let cashAmount: Double
    let deliveryAttempts: Int
    let deliveryDayOffset: Int
    let proofDeliveryCount: Int
    let proofCashCount: Int
    let proofDeliveryOk: Bool
    let proofCashRequired: Bool
    let proofCashOk: Bool

    var id: String { orderNo }
    var isOut: Bool { status == "out_delivery" }
    var isFinished: Bool { status == "delivered" || status == "completed" }
    var isPicked: Bool { status == "out_delivery" || status == "delivered" || status == "completed" }

    var fullAddress: String {
        let tail = [suburb, stateName, postcode].filter { !$0.isEmpty }.joined(separator: " ")
        if !address.isEmpty && !tail.isEmpty { return address + ", " + tail }
        return address.isEmpty ? tail : address
    }

    var statusText: String {
        switch status {
        case "assigned": return tr("待取货", "待取貨", "To pick up")
        case "out_delivery": return tr("配送中", "配送中", "Out for delivery")
        case "delivered": return tr("已送达", "已送達", "Delivered")
        case "completed": return tr("已完成", "已完成", "Completed")
        case "packing": return tr("打包中", "打包中", "Packing")
        default: return status
        }
    }

    /// 同步/取货/送达按钮动作判断用
    var hasPhotoIssue: Bool {
        if status != "delivered" && status != "completed" { return false }
        if !proofDeliveryOk { return true }
        if proofCashRequired && !proofCashOk { return true }
        return false
    }
}

// MARK: - 包裹

struct SBlocker {
    let code: String
    let message: String
}

struct SPackage {
    let key: String
    let packageNo: String
    let repOrderNo: String
    let primaryOrderNo: String
    let orderNos: [String]
    let pendingOrderNos: [String]
    let deliverTargetNos: [String]
    let orderCount: Int
    let deliveryCount: Int
    let cashCount: Int
    let deliveryPhotoCount: Int
    let cashPhotoCount: Int
    let cashOrderCount: Int
    let needsConfirm: Bool
    let canPickup: Bool
    let pickupNeedsConfirm: Bool
    let canArrive: Bool
    let canDeliver: Bool
    let canDefer: Bool
    let isDeferred: Bool
    let isRedeliveryReady: Bool
    let isDeliveredAll: Bool
    let isProofComplete: Bool
    let isMissingDelivery: Bool
    let isMissingCash: Bool
    let isNeedsFix: Bool
    let cashRequired: Bool
    let cashRequiredAll: Bool
    let isDeliveryPhotoRequired: Bool
    let isCashPhotoRequired: Bool
    let cashOrderNos: [String]
    let cashAllOrderNos: [String]
    let cashTotal: Double
    let cashAllTotal: Double
    let cashPendingTotal: Double
    let blockers: [SBlocker]
    let stopLat: Double
    let stopLng: Double
    let stopAddress: String
    let stopName: String
    let stopOrderNo: String
    let pickupOk: Bool
    let pickupUnpicked: [String]
    let previewGroup: String
    let arrivalCode: String
    let arrivalOk: Bool
}

// MARK: - 其它服务端对象

struct SProofRow {
    let id: String
    let orderNo: String
    let kind: String
    let note: String
    let createdAt: String
    let rider: String
}

struct SWave {
    let key: String
    let label: String
    let at: Double
    let hasBatch: Bool
    let repOrderNos: [String]
    let memberOrderNos: [String]
    let hasOut: Bool
    let hasAssigned: Bool
    let hasPacking: Bool
    let sortGroup: Int
}

struct STaskState {
    let openCount: Int
    let deliveredCount: Int
    let outDeliveryCount: Int
    let hasOpen: Bool
    let isAllComplete: Bool
    let total: Int
}

struct SDuty {
    let status: String
    let note: String
    var isOnline: Bool { status == "online" }
    var isSuspended: Bool { status == "suspended" }
}

struct SSessionPolicy {
    let heartbeatSeconds: Int
    let refreshSeconds: Int
}

struct SHome {
    let address: String
    let suburb: String
    let stateName: String
    let postcode: String
    let lat: Double
    let lng: Double
    let placeId: String
}

struct STrip {
    let day: String
    let waveKey: String
    let orderNos: [String]
    let isSaved: Bool
}

struct STaskCard: Identifiable {
    let id: String
    let pkg: SPackage?
    let rep: SOrder
    let members: [SOrder]
    let isHistoric: Bool
    let isFuture: Bool
    let isPendingPickup: Bool
}

// MARK: - bundle 快照

final class SBundle {
    let raw: [String: Any]
    let rider: String
    let ownerId: String
    let isFixed: Bool
    let serverDate: String
    let fixedRetentionHours: Int
    let defaultCurrency: String
    let isTestMode: Bool
    let selfClaimEnabled: Bool
    let orders: [SOrder]
    private let orderByNo: [String: SOrder]
    let packages: [SPackage]
    let pkgByKey: [String: SPackage]
    let proofs: [SProofRow]
    let waves: [SWave]
    let activeWaveKey: String
    let runnableOrderNos: [String]
    let orderedOrderNos: [String]
    let pendingPackageCount: Int
    let pickedPackageCount: Int
    let missingPhotoPackageCount: Int
    let historicCount: Int
    let futureCount: Int
    let priorityCount: Int
    let breakEvenOrders: Int
    let tripTargetHoursMin: Double
    let tripTargetHoursMax: Double
    let taskState: STaskState?
    let duty: SDuty
    let session: SSessionPolicy
    let home: SHome?
    let trip: STrip?
    let verification: [String: Any]
    let warehouseLat: Double
    let warehouseLng: Double
    let warehouseAddress: String
    let heartbeatSeconds: Int
    let refreshSeconds: Int

    init(rawJson: String, fixedRetentionHours fallbackRetention: Int) {
        let data = rawJson.data(using: .utf8) ?? Data()
        let root = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] ?? [:]
        raw = root
        rider = jStr(root["rider"])
        ownerId = jStr(root["ownerId"])
        isFixed = jBool(root["fixed"])
        serverDate = jStr(root["serverDate"])
        fixedRetentionHours = jInt(root["fixedRetentionHours"]) > 0 ? jInt(root["fixedRetentionHours"]) : fallbackRetention

        let config = jDict(root["config"])
        let rules = jDict(config["rules"])
        let store = jDict(config["store"])
        defaultCurrency = Money.code(jStr(config["defaultCurrency"]).isEmpty ? jStr(store["currency"]) : jStr(config["defaultCurrency"]))
        isTestMode = jBool(config["testMode"])
        selfClaimEnabled = jBool(jDict(rules["dispatch"])["allowCourierSelfClaim"])

        let wh = jDict(config["warehouse"])
        warehouseLat = jDbl(wh["lat"])
        warehouseLng = jDbl(wh["lng"])
        warehouseAddress = jStr(wh["address"])

        // 订单凭证状态
        let proofStatus = jDict(root["orderProofStatus"])
        var orderList: [SOrder] = []
        var orderMap: [String: SOrder] = [:]
        for item in jArr(root["orders"]) {
            let o = jDict(item)
            let no = jStr(o["order_no"])
            if no.isEmpty { continue }
            let flags = jDict(o["flags"])
            let geo = jDict(o["geo"])
            let ps = jDict(proofStatus[no])
            let lat = jDbl(o["dest_lat"]) != 0 ? jDbl(o["dest_lat"]) : jDbl(geo["lat"])
            let lng = jDbl(o["dest_lng"]) != 0 ? jDbl(o["dest_lng"]) : jDbl(geo["lng"])
            let order = SOrder(
                orderNo: no,
                packageNo: jStr(o["package_no"]).trimmingCharacters(in: .whitespacesAndNewlines),
                status: jStr(o["status"]),
                customerName: jStr(o["customer_name"]),
                phone: jStr(o["phone"]),
                address: jStr(o["address"]),
                suburb: jStr(o["dest_suburb"]),
                stateName: jStr(o["dest_state"]),
                postcode: jStr(o["postcode"]),
                payMethod: jStr(o["pay_method"]).lowercased(),
                currency: Money.code(jStr(o["currency"])),
                total: jDbl(o["total"]),
                isCash: jBool(flags["cash"]) || jDbl(o["cashAmount"]) > 0,
                isPriority: jBool(flags["priority"]),
                isDeferred: jBool(o["deferred"]),
                isRedeliveryReady: jBool(o["redeliveryReady"]),
                isFuture: jBool(o["isFuture"]),
                isHistoric: jBool(o["isHistoric"]),
                note: jStr(o["customerNote"]).isEmpty ? jStr(o["notes"]) : jStr(o["customerNote"]),
                timeSlot: jStr(o["timeSlotResolved"]).isEmpty ? jStr(o["time_slot"]) : jStr(o["timeSlotResolved"]),
                deliveryMethod: jStr(o["delivery_method"]),
                createdAt: jStr(o["created_at"]),
                deliveredAt: jStr(o["delivered_at"]),
                deliveryDate: jStr(o["deliveryDate"]).isEmpty ? jStr(o["delivery_date"]) : jStr(o["deliveryDate"]),
                waveLabel: jStr(o["waveLabel"]),
                promiseText: jStr(o["promiseText"]),
                scheduleText: jStr(o["scheduleText"]),
                tier: jStr(o["tier"]),
                deferReason: jStr(o["delivery_defer_reason"]),
                deferredAt: jStr(o["delivery_deferred_at"]),
                destLat: lat,
                destLng: lng,
                cashAmount: jDbl(o["cashAmount"]),
                deliveryAttempts: jInt(o["delivery_attempts"]),
                deliveryDayOffset: jInt(o["deliveryDayOffset"]),
                proofDeliveryCount: jInt(ps["deliveryCount"]),
                proofCashCount: jInt(ps["cashCount"]),
                proofDeliveryOk: ps["deliveryOk"] == nil ? jInt(ps["deliveryCount"]) > 0 : jBool(ps["deliveryOk"]),
                proofCashRequired: jBool(ps["cashRequired"]),
                proofCashOk: ps["cashOk"] == nil ? true : jBool(ps["cashOk"])
            )
            orderList.append(order)
            orderMap[no] = order
        }
        orders = orderList
        orderByNo = orderMap

        // 包裹
        var pkgList: [SPackage] = []
        var pkgMap: [String: SPackage] = [:]
        for item in jArr(root["packages"]) {
            let p = jDict(item)
            let key = jStr(p["key"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty { continue }
            let actions = jDict(p["actions"])
            let ps = jDict(p["proofState"])
            let stop = jDict(p["stop"])
            let pickup = jDict(p["pickup"])
            let arrival = jDict(p["arrival"])
            let blockers = jArr(p["blockers"]).map { b -> SBlocker in
                let bd = jDict(b)
                return SBlocker(code: jStr(bd["code"]), message: jStr(bd["message"]))
            }
            // 3.5.8：待签收/待交付订单号在 proofState.pendingOrderNos，缺失回退 deliverTargetNos（与网页 proofPkgInfo 一致）
            var pendingNos = jStrings(ps["pendingOrderNos"])
            if pendingNos.isEmpty { pendingNos = jStrings(ps["deliverTargetNos"]) }
            let pkgNo = jStr(p["packageNo"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let pkg = SPackage(
                key: key,
                packageNo: pkgNo,
                repOrderNo: jStr(p["repOrderNo"]),
                primaryOrderNo: jStr(p["primaryOrderNo"]),
                orderNos: jStrings(p["orderNos"]),
                pendingOrderNos: pendingNos,
                deliverTargetNos: jStrings(ps["deliverTargetNos"]),
                orderCount: jInt(p["orderCount"]),
                deliveryCount: jInt(ps["deliveryCount"]),
                cashCount: jInt(ps["cashCount"]),
                deliveryPhotoCount: jInt(ps["deliveryPhotoCount"]),
                cashPhotoCount: jInt(ps["cashPhotoCount"]),
                cashOrderCount: jInt(ps["cashOrderCount"]),
                needsConfirm: jBool(p["needsConfirm"]),
                canPickup: jBool(actions["canPickup"]),
                pickupNeedsConfirm: jBool(actions["pickupNeedsConfirm"]),
                canArrive: jBool(actions["canArrive"]),
                canDeliver: jBool(actions["canDeliver"]),
                canDefer: jBool(actions["canDefer"]),
                isDeferred: jBool(p["deferred"]),
                isRedeliveryReady: jBool(p["redeliveryReady"]),
                isDeliveredAll: jBool(ps["deliveredAll"]),
                isProofComplete: jBool(ps["complete"]),
                isMissingDelivery: jBool(ps["missingDelivery"]),
                isMissingCash: jBool(ps["missingCash"]),
                isNeedsFix: jBool(ps["needsFix"]),
                cashRequired: jBool(ps["cashRequired"]),
                cashRequiredAll: jBool(ps["cashRequiredAll"]),
                isDeliveryPhotoRequired: jBool(ps["deliveryPhotoRequired"]),
                isCashPhotoRequired: jBool(ps["cashPhotoRequired"]),
                cashOrderNos: jStrings(ps["cashOrderNos"]),
                cashAllOrderNos: jStrings(ps["cashAllOrderNos"]),
                cashTotal: jDbl(p["cashTotal"]),
                cashAllTotal: jDbl(ps["cashAllTotal"]),
                cashPendingTotal: jDbl(ps["cashPendingTotal"]),
                blockers: blockers,
                stopLat: jDbl(stop["lat"]),
                stopLng: jDbl(stop["lng"]),
                stopAddress: jStr(stop["address"]),
                stopName: jStr(stop["name"]),
                stopOrderNo: jStr(stop["orderNo"]),
                pickupOk: jBool(pickup["ok"]),
                pickupUnpicked: jStrings(pickup["unpicked"]),
                previewGroup: jStr(p["previewGroup"]),
                arrivalCode: jStr(arrival["code"]),
                arrivalOk: jBool(arrival["ok"])
            )
            pkgList.append(pkg)
            pkgMap[key] = pkg
        }
        packages = pkgList
        pkgByKey = pkgMap

        // 凭证
        proofs = jArr(root["proofs"]).map { item in
            let p = jDict(item)
            return SProofRow(
                id: jStr(p["id"]),
                orderNo: jStr(p["order_no"]).isEmpty ? jStr(p["orderNo"]) : jStr(p["order_no"]),
                kind: jStr(p["kind"]),
                note: jStr(p["note"]),
                createdAt: jStr(p["created_at"]).isEmpty ? jStr(p["createdAt"]) : jStr(p["created_at"]),
                rider: jStr(p["rider"])
            )
        }

        // 波次
        waves = jArr(root["waveBuckets"]).map { item in
            let w = jDict(item)
            return SWave(
                key: jStr(w["key"]),
                label: jStr(w["label"]),
                at: jDbl(w["at"]),
                hasBatch: jBool(w["hasBatch"]),
                repOrderNos: jStrings(w["repOrderNos"]),
                memberOrderNos: jStrings(w["memberOrderNos"]),
                hasOut: jBool(w["hasOut"]),
                hasAssigned: jBool(w["hasAssigned"]),
                hasPacking: jBool(w["hasPacking"]),
                sortGroup: jInt(w["sortGroup"])
            )
        }
        let taskGroups = jDict(root["taskGroups"])
        activeWaveKey = jStr(taskGroups["activeWaveKey"]).isEmpty ? jStr(root["activeWaveKey"]) : jStr(taskGroups["activeWaveKey"])
        runnableOrderNos = jStrings(taskGroups["runnableOrderNos"])

        let tv = jDict(root["taskView"])
        orderedOrderNos = jStrings(tv["orderedOrderNos"])
        pendingPackageCount = jInt(tv["pendingPackageCount"])
        pickedPackageCount = jInt(tv["pickedPackageCount"])
        missingPhotoPackageCount = jInt(tv["missingPhotoPackageCount"])
        historicCount = jInt(tv["historicCount"])
        futureCount = jInt(tv["futureCount"])
        priorityCount = jInt(tv["priorityCount"])
        breakEvenOrders = jInt(tv["breakEvenOrders"]) > 0 ? jInt(tv["breakEvenOrders"]) : 8
        tripTargetHoursMin = jDbl(tv["tripTargetHoursMin"]) > 0 ? jDbl(tv["tripTargetHoursMin"]) : 2.5
        tripTargetHoursMax = jDbl(tv["tripTargetHoursMax"]) > 0 ? jDbl(tv["tripTargetHoursMax"]) : 3.0

        if let ts = root["taskState"] as? [String: Any] {
            taskState = STaskState(
                openCount: jInt(ts["openCount"]),
                deliveredCount: jInt(ts["deliveredCount"]),
                outDeliveryCount: jInt(ts["outDeliveryCount"]),
                hasOpen: jBool(ts["hasOpen"]),
                isAllComplete: jBool(ts["allComplete"]),
                total: jInt(ts["total"])
            )
        } else {
            taskState = nil
        }

        let dutyDict = jDict(root["duty"])
        let ds = jStr(dutyDict["status"])
        duty = SDuty(status: ds.isEmpty ? "offline" : ds, note: jStr(dutyDict["note"]))

        let sp = jDict(root["sessionPolicy"])
        session = SSessionPolicy(
            heartbeatSeconds: jInt(sp["heartbeatSeconds"]) > 0 ? jInt(sp["heartbeatSeconds"]) : 60,
            refreshSeconds: jInt(sp["refreshSeconds"]) > 0 ? jInt(sp["refreshSeconds"]) : 20
        )
        heartbeatSeconds = session.heartbeatSeconds
        refreshSeconds = session.refreshSeconds

        if let h = root["home"] as? [String: Any] {
            home = SHome(
                address: jStr(h["address"]),
                suburb: jStr(h["suburb"]),
                stateName: jStr(h["state"]),
                postcode: jStr(h["postcode"]),
                lat: jDbl(h["lat"]),
                lng: jDbl(h["lng"]),
                placeId: jStr(h["placeId"])
            )
        } else {
            home = nil
        }

        if let t = root["trip"] as? [String: Any] {
            trip = STrip(day: jStr(t["day"]), waveKey: jStr(t["waveKey"]), orderNos: jStrings(t["orderNos"]), isSaved: jBool(t["saved"]))
        } else {
            trip = nil
        }

        verification = jDict(root["verification"])
    }

    func order(_ no: String) -> SOrder? { orderByNo[no] }

    func pkgKey(of o: SOrder) -> String { o.packageNo.isEmpty ? "o:" + o.orderNo : "p:" + o.packageNo }

    func pkg(of o: SOrder) -> SPackage? { pkgByKey[pkgKey(of: o)] }

    func members(ofPkg p: SPackage) -> [SOrder] {
        var out: [SOrder] = []
        for no in p.orderNos {
            if let o = orderByNo[no] { out.append(o) }
        }
        return out
    }

    func members(of o: SOrder) -> [SOrder] {
        guard let p = pkg(of: o) else { return [o] }
        let ms = members(ofPkg: p)
        return ms.isEmpty ? [o] : ms
    }

    func rep(of o: SOrder) -> SOrder {
        if let p = pkg(of: o), !p.repOrderNo.isEmpty, let r = orderByNo[p.repOrderNo] { return r }
        return o
    }

    func primaryOrder(of p: SPackage) -> SOrder? {
        if !p.primaryOrderNo.isEmpty, let o = orderByNo[p.primaryOrderNo] { return o }
        if let o = orderByNo[p.orderNos.first ?? ""] { return o }
        return nil
    }

    func proofs(forOrderNo no: String) -> [SProofRow] {
        proofs.filter { $0.orderNo == no }
    }

    /// 任务页卡片列表（按服务端 orderedOrderNos 顺序，按包裹合并）
    func taskCards() -> [STaskCard] {
        var seen = Set<String>()
        var out: [STaskCard] = []
        for no in orderedOrderNos {
            guard let o = orderByNo[no] else { continue }
            let key = pkgKey(of: o)
            if seen.contains(key) { continue }
            seen.insert(key)
            let p = pkg(of: o) ?? pkgByKey[key]
            let repO = rep(of: o)
            let ms = members(of: o)
            let historic = ms.allSatisfy { $0.isHistoric }
            let future = ms.allSatisfy { $0.isFuture } || (p?.arrivalCode == "FUTURE")
            let pendingPickup: Bool
            if let pk = p {
                pendingPickup = pk.canPickup
            } else {
                pendingPickup = ms.contains { $0.status == "assigned" || $0.status == "packing" }
            }
            out.append(STaskCard(id: key, pkg: p, rep: repO, members: ms, isHistoric: historic, isFuture: future, isPendingPickup: pendingPickup))
        }
        return out
    }

    /// 今日已送达单数（我的信息）
    var todayDeliveredCount: Int {
        orders.filter { $0.isFinished && $0.deliveredAt.hasPrefix(serverDate) }.count
    }

    /// 今日签收照片数
    var todaySignedPhotoCount: Int {
        orders.filter { $0.isFinished }.reduce(0) { $0 + $1.proofDeliveryCount }
    }

    /// P1-26 我的页统计口径（全部已完成订单数 / 全部签收凭证数）
    var allFinishedOrderCount: Int {
        orders.filter { $0.isFinished }.count
    }

    var allSignedPhotoCount: Int {
        orders.filter { $0.isFinished }.reduce(0) { $0 + $1.proofDeliveryCount + $1.proofCashCount }
    }

    var missingPhotoPackages: [SPackage] {
        packages.filter { $0.isNeedsFix }
    }

    /// 网页 me 页口径：签收照片 = proofs 中归属当前 rider 的行数
    func proofRows(forRider r: String) -> [SProofRow] {
        let who = r.trimmingCharacters(in: .whitespacesAndNewlines)
        return proofs.filter { p in
            if !who.isEmpty && !p.rider.isEmpty { return p.rider == who }
            // 无 rider 字段（旧数据）回退为该订单属于当前骑手
            return order(p.orderNo) != nil && (who.isEmpty || rider == who)
        }
    }

    /// 网页 me 页口径：今日完成 = 全部 delivered/completed 订单数
    var deliveredOrderCount: Int {
        orders.filter { $0.isFinished }.count
    }

    /// 任务包是否在指定波次（任一单成员属于该波次）
    func cardInWave(_ card: STaskCard, wave: SWave) -> Bool {
        let members = Set(wave.memberOrderNos + wave.repOrderNos)
        if members.isEmpty { return false }
        return members.contains(card.rep.orderNo) || card.members.contains { members.contains($0.orderNo) }
    }
}

extension STaskCard {
    var anyAssigned: Bool { members.contains { $0.status == "assigned" } }
    var anyOut: Bool { members.contains { $0.isOut } }
    var anyPacking: Bool { members.contains { $0.status == "packing" } }
    var allDone: Bool { !members.isEmpty && members.allSatisfy { $0.isFinished } }
    var merged: Bool { members.count > 1 }
}

// MARK: - 简单响应解析

struct GeoPlace {
    let label: String
    let line1: String
    let suburb: String
    let stateName: String
    let postcode: String
    let lat: Double
    let lng: Double
    let placeId: String
}

func parseGeoPlace(_ raw: [String: Any]) -> GeoPlace {
    let r = jDict(raw["result"]).isEmpty ? (jDict(raw["candidate"]).isEmpty ? raw : jDict(raw["candidate"])) : jDict(raw["result"])
    let formatted = jStr(r["formattedAddress"])
    let line1 = jStr(r["line1"])
    return GeoPlace(
        label: formatted.isEmpty ? (line1.isEmpty ? jStr(r["label"]) : line1) : formatted,
        line1: line1.isEmpty ? formatted : line1,
        suburb: jStr(r["suburb"]),
        stateName: jStr(r["state"]),
        postcode: jStr(r["postcode"]),
        lat: jDbl(r["lat"]),
        lng: jDbl(r["lng"]),
        placeId: jStr(r["placeId"])
    )
}

func parseJsonDict(_ text: String) -> [String: Any] {
    guard let d = text.data(using: .utf8) else { return [:] }
    return (try? JSONSerialization.jsonObject(with: d, options: [])) as? [String: Any] ?? [:]
}

func jsonString(_ obj: Any) -> String {
    guard JSONSerialization.isValidJSONObject(obj), let d = try? JSONSerialization.data(withJSONObject: obj, options: []) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
}