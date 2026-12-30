import Foundation
import SwiftUI
import Shared

extension CourierOrder {
    var outForDelivery: Bool { status == "out_delivery" }
    var pickedUp: Bool { status == "out_delivery" || status == "delivered" || status == "completed" }
    var finished: Bool { status == "delivered" || status == "completed" }
    var statusText: String {
        switch status {
        case "assigned": return "待取货"
        case "out_delivery": return "配送中"
        case "delivered": return "已送达"
        case "completed": return "已完成"
        case "delivery_deferred": return "已暂缓"
        default: return status
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case launching
        case siteSelect
        case urlAccess
        case login
        case pending
        case main
    }

    @Published var phase: Phase = .launching
    @Published var site: SiteOption? = nil

    // URL 受控握手状态
    @Published var urlStage: String = ""
    @Published var urlMessage: String = ""
    @Published var urlCode: String = ""
    @Published var urlBlocked: Bool = false

    // 全局提示
    @Published var banner: String? = nil
    @Published var busy: Bool = false

    // 登录
    @Published var account: String = ""
    @Published var password: String = ""
    @Published var remember: Bool = true
    @Published var verificationRequired: Bool = true
    @Published var slots: [RiderSlot] = []
    @Published var slotsLoading: Bool = false

    // 花名核验
    @Published var riderName: String = ""
    @Published var pendingStatus: String = ""
    @Published var pendingNote: String = ""
    @Published var deviceToken: String = ""
    @Published var deviceName: String = ""

    // 主界面
    @Published var bundle: BundleData? = nil
    @Published var dutyOn: Bool = false
    @Published var lastRefresh: Date? = nil

    let client: CourierClient
    let appVersion: String = "2.1.0"

    private var handshakeTask: Task<Void, Never>? = nil
    private var pendingTask: Task<Void, Never>? = nil
    private var heartbeatTask: Task<Void, Never>? = nil

    init() {
        let defaults = UserDefaults.standard
        var dev = defaults.string(forKey: "bris_device_token") ?? ""
        if dev.isEmpty {
            dev = UUID().uuidString.lowercased()
            defaults.set(dev, forKey: "bris_device_token")
        }
        var dn = defaults.string(forKey: "bris_device_name") ?? ""
        if dn.isEmpty {
            dn = "iPhone"
            defaults.set(dn, forKey: "bris_device_name")
        }
        self.deviceToken = dev
        self.deviceName = dn

        let getter: (String) -> String? = { key in UserDefaults.standard.string(forKey: key) }
        let setter: (String, String) -> Void = { key, value in UserDefaults.standard.set(value, forKey: key) }
        self.client = CourierClient(
            storeGet: getter,
            storePut: setter,
            userAgent: "BRIS-CourierApp/2.1.0 (BRISNative iOS)"
        )
    }

    // MARK: - 启动与站点

    func bootstrap() {
        let saved = client.baseUrl
        if !saved.isEmpty, let match = Sites.shared.all.first(where: { $0.baseUrl == saved }) {
            site = match
            startHandshake()
        } else {
            phase = .siteSelect
        }
    }

    func chooseSite(_ s: SiteOption) {
        site = s
        client.setSite(url: s.baseUrl)
        banner = nil
        startHandshake()
    }

    func backToSites() {
        handshakeTask?.cancel()
        pendingTask?.cancel()
        heartbeatTask?.cancel()
        phase = .siteSelect
    }

    // MARK: - 网关授权握手

    func startHandshake() {
        handshakeTask?.cancel()
        urlBlocked = false
        urlCode = ""
        urlStage = "handshake"
        urlMessage = "正在连接站点…"
        phase = .urlAccess
        handshakeTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let res = try await self.client.ensureUrlAccess(userName: self.riderName, onState: { st in
                    Task { @MainActor in
                        self.urlStage = st.stage
                        self.urlMessage = st.message
                        self.urlCode = st.referenceCode
                    }
                })
                if Task.isCancelled { return }
                if res.isAllowed {
                    self.urlStage = res.stage
                    self.urlMessage = "已授权，正在进入…"
                    await self.afterAccess()
                } else {
                    self.urlBlocked = true
                    self.urlStage = res.stage
                    self.urlMessage = res.message
                }
            } catch {
                if Task.isCancelled { return }
                self.urlBlocked = true
                self.urlStage = "error"
                self.urlMessage = AppModel.describe(error)
            }
        }
    }

    /// 网关放行后的入口：有有效会话则直接进主界面，否则进入登录/花名页。
    func afterAccess() async {
        banner = nil
        do {
            let sess = try await client.fixedSession()
            if sess.isAuthenticated {
                if !sess.account.isEmpty { account = sess.account }
                if !sess.rider.isEmpty { riderName = sess.rider }
            }
            let cfg = try await client.verificationConfig()
            verificationRequired = cfg.isVerificationRequired
            if sess.isAuthenticated || !cfg.isVerificationRequired {
                if let b = try? await client.bundle() {
                    applyBundle(b)
                    phase = .main
                    startHeartbeat()
                    return
                }
            }
            phase = .login
            if sess.isAuthenticated {
                await loadSlots()
            }
        } catch {
            if !handleCommon(error) {
                banner = AppModel.describe(error)
                phase = .login
            }
        }
    }

    // MARK: - 固定账号登录 / 花名

    func doFixedLogin() async {
        let acc = account.trimmingCharacters(in: .whitespacesAndNewlines)
        if acc.isEmpty || password.isEmpty {
            banner = "请输入账号和密码"
            return
        }
        busy = true
        banner = nil
        defer { busy = false }
        do {
            let s = try await client.fixedLogin(account: acc, password: password, remember: remember)
            if !s.rider.isEmpty { riderName = s.rider }
            password = ""
            await loadSlots()
        } catch {
            if !handleCommon(error) { banner = AppModel.describe(error) }
        }
    }

    func loadSlots() async {
        slotsLoading = true
        defer { slotsLoading = false }
        do {
            let av = try await client.riderAvailability()
            slots = av.riders
        } catch {
            if !handleCommon(error) { banner = AppModel.describe(error) }
        }
    }

    /// 以游客/固定账号身份提交花名核验（可选自拍 dataURL），成功后进入等待授权页。
    func submitName(_ name: String, photoDataUrl: String = "") async {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty {
            banner = "请输入或选择花名"
            return
        }
        busy = true
        banner = nil
        defer { busy = false }
        do {
            let st = try await client.submitVerification(
                deviceToken: deviceToken,
                riderName: n,
                deviceLabel: deviceName,
                photoDataUrl: photoDataUrl,
                force: false
            )
            riderName = n
            pendingStatus = st.status.isEmpty ? "pending" : st.status
            pendingNote = st.note
            phase = .pending
            startPendingPoll()
        } catch {
            if !handleCommon(error) { banner = AppModel.describe(error) }
        }
    }

    // MARK: - 等待花名批准

    func startPendingPoll() {
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            guard let self = self else { return }
            var rounds = 0
            while !Task.isCancelled && rounds < 720 {
                rounds += 1
                await self.checkPendingOnce()
                if self.phase != .pending { break }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func checkPendingOnce() async {
        do {
            let st = try await client.verificationStatus()
            let s = st.status
            if !s.isEmpty { pendingStatus = s }
            if !st.note.isEmpty { pendingNote = st.note }
            if s == "rejected" || s == "denied" || s == "revoked" || s == "expired" {
                return
            }
            // 状态不是 pending 时尝试直接拉任务单；成功说明已批准并已下发会话 Cookie
            if s != "pending" && !s.isEmpty {
                do {
                    let b = try await client.bundle()
                    pendingTask?.cancel()
                    applyBundle(b)
                    phase = .main
                    startHeartbeat()
                } catch {
                    // 尚未生效，下一轮继续
                }
            } else if s.isEmpty {
                if let b = try? await client.bundle(), b.rider == riderName || !b.rider.isEmpty {
                    pendingTask?.cancel()
                    applyBundle(b)
                    phase = .main
                    startHeartbeat()
                }
            }
        } catch {
            _ = handleCommon(error)
        }
    }

    // MARK: - 主界面数据

    func applyBundle(_ b: BundleData) {
        bundle = b
        dutyOn = b.duty.isOnline
        if !b.rider.isEmpty { riderName = b.rider }
        lastRefresh = Date()
    }

    func refreshBundle(silent: Bool = false) async {
        if !silent { busy = true }
        defer { if !silent { busy = false } }
        do {
            let b = try await client.bundle()
            applyBundle(b)
            if !silent { banner = nil }
        } catch {
            let code = AppModel.codeOf(error)
            if code == "SESSION" || code == "SUSPENDED" {
                heartbeatTask?.cancel()
                phase = .login
                banner = AppModel.describe(error)
            } else if !silent {
                if !handleCommon(error) { banner = AppModel.describe(error) }
            }
        }
    }

    func startHeartbeat() {
        heartbeatTask?.cancel()
        let hb = max(30, Int(bundle?.heartbeatSeconds ?? 60))
        let refresh = max(15, Int(bundle?.refreshSeconds ?? 20))
        heartbeatTask = Task { [weak self] in
            guard let self = self else { return }
            var elapsed = 0
            while !Task.isCancelled && self.phase == .main {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled || self.phase != .main { break }
                elapsed += 5
                if elapsed >= hb {
                    elapsed = 0
                    do {
                        _ = try await self.client.heartbeat()
                    } catch {
                        let code = AppModel.codeOf(error)
                        if code == "SESSION" || code == "SUSPENDED" {
                            self.heartbeatTask?.cancel()
                            self.phase = .login
                            self.banner = AppModel.describe(error)
                            break
                        }
                    }
                }
                if let lr = self.lastRefresh, Date().timeIntervalSince(lr) >= Double(refresh) {
                    await self.refreshBundle(silent: true)
                }
            }
        }
    }

    func toggleDuty() async {
        busy = true
        banner = nil
        defer { busy = false }
        do {
            if dutyOn {
                _ = try await client.dutyOff()
            } else {
                _ = try await client.dutyOn()
            }
            await refreshBundle(silent: true)
        } catch {
            if !handleCommon(error) { banner = AppModel.describe(error) }
        }
    }

    // MARK: - 任务操作

    func pickup(_ order: CourierOrder) async -> (Bool, String) {
        busy = true
        defer { busy = false }
        do {
            let r = try await client.pickup(orderNo: order.orderNo, packageNo: order.packageNo)
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? "取货成功" : r.message)
        } catch {
            if handleCommon(error) { return (false, AppModel.describe(error)) }
            return (false, AppModel.describe(error))
        }
    }

    func pickupByCode(_ code: String) async -> (Bool, String) {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return (false, "扫码内容为空") }
        busy = true
        defer { busy = false }
        do {
            let r = try await client.pickupByCode(scanned: c)
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? "取货成功" : r.message)
        } catch {
            _ = handleCommon(error)
            return (false, AppModel.describe(error))
        }
    }

    func arrive(_ order: CourierOrder) async -> (Bool, String) {
        busy = true
        defer { busy = false }
        do {
            let r = try await client.arrive(orderNo: order.orderNo)
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? "已到达目的地" : r.message)
        } catch {
            _ = handleCommon(error)
            return (false, AppModel.describe(error))
        }
    }

    func deliver(
        _ order: CourierOrder,
        handover: String,
        note: String,
        deliveryPhotos: [String],
        cashPhotos: [String]
    ) async -> (Bool, String) {
        busy = true
        defer { busy = false }
        do {
            let r = try await client.deliverPackage(
                orderNo: order.orderNo,
                packageNo: order.packageNo,
                handover: handover,
                note: note,
                deliveryPhotos: deliveryPhotos,
                cashPhotos: cashPhotos
            )
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? "已送达" : r.message)
        } catch {
            _ = handleCommon(error)
            return (false, AppModel.describe(error))
        }
    }

    func undeliver(_ order: CourierOrder, reason: String, note: String) async -> (Bool, String) {
        busy = true
        defer { busy = false }
        do {
            let r = try await client.undeliver(
                orderNo: order.orderNo,
                packageNo: order.packageNo,
                reason: reason,
                note: note,
                hasLocation: false,
                lat: 0,
                lng: 0,
                accuracy: 0
            )
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? "已提交未送达" : r.message)
        } catch {
            _ = handleCommon(error)
            return (false, AppModel.describe(error))
        }
    }

    // MARK: - 账号

    func logoutCourier() async {
        heartbeatTask?.cancel()
        pendingTask?.cancel()
        _ = try? await client.logout()
        client.logoutCookies()
        bundle = nil
        dutyOn = false
        slots = []
        pendingStatus = ""
        pendingNote = ""
        riderName = ""
        password = ""
        phase = .login
    }

    func resetIdentity() async {
        heartbeatTask?.cancel()
        pendingTask?.cancel()
        _ = try? await client.resetIdentity()
        client.logoutCookies()
        let nd = UUID().uuidString.lowercased()
        deviceToken = nd
        UserDefaults.standard.set(nd, forKey: "bris_device_token")
        bundle = nil
        slots = []
        dutyOn = false
        pendingStatus = ""
        pendingNote = ""
        riderName = ""
        password = ""
        account = ""
        phase = .login
    }

    // MARK: - 错误处理

    /// 处理需要全局切换页面的错误（网关授权失效 → 重新握手；会话失效 → 回登录页）。返回 true 表示已接管。
    @discardableResult
    func handleCommon(_ error: Error) -> Bool {
        let code = AppModel.codeOf(error)
        if code == "URL_ACCESS" {
            startHandshake()
            return true
        }
        if code == "SESSION" || code == "SUSPENDED" {
            heartbeatTask?.cancel()
            pendingTask?.cancel()
            client.logoutCookies()
            banner = AppModel.describe(error)
            if phase == .main || phase == .pending {
                phase = .login
            }
            return true
        }
        return false
    }

    static func codeOf(_ error: Error) -> String {
        let ns = error as NSError
        if let ke = ns.userInfo["KotlinException"] as? CourierException {
            return ke.code
        }
        return ""
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if let ke = ns.userInfo["KotlinException"] as? CourierException {
            let msg = ke.message ?? ""
            if !msg.isEmpty { return msg }
        }
        return ns.localizedDescription
    }
}