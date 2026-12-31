import Foundation
import SwiftUI
import Shared
import UIKit
import CoreLocation
import Combine

extension Error {
    var courierException: CourierException? {
        (self as NSError).userInfo["KotlinException"] as? CourierException
    }
    var cCode: String { courierException?.code ?? "" }
    var cServerCode: String { courierException?.serverCode ?? "" }
    var cRawBody: String { courierException?.rawBody ?? "" }
    var cStatus: Int { Int(courierException?.httpStatus ?? 0) }
    var cRetryable: Bool { courierException?.retryable ?? false }
    var cMessage: String {
        if let m = courierException?.message, !m.isEmpty { return m }
        return (self as NSError).localizedDescription
    }
}

struct ScanResultInfo {
    let ok: Bool
    let message: String
    let data: [String: Any]
    let errorCode: String
}

struct SRouteLegInfo {
    let orderNo: String
    let km: Double
    let driveMin: Double
    let lat: Double
    let lng: Double
    let group: String
}

struct SRoutePlan {
    let orderNos: [String]
    let km: Double
    let minutes: Double
    let legs: [SRouteLegInfo]
    let longLeg: Bool
    let truncated: Bool
    let totalEligible: Int
}

struct GeoCoordPoint {
    let orderNo: String
    let lat: Double
    let lng: Double
    let group: String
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
    enum LoginTab: Equatable { case flow, fixed }
    enum SyncState: Equatable { case ok, syncing, failed(String) }

    // MARK: - 基础
    @Published var phase: Phase = .launching
    @Published var site: SiteOption? = nil
    @Published var banner: String? = nil
    @Published var notice: String? = nil
    @Published var busy: Bool = false
    @Published var activeTab: Int = 0

    // D6 多语言 / D7 主题
    @Published var language: String = AppLang.current
    @Published var themeKey: String = AppThemes.normalize(UserDefaults.standard.string(forKey: "bris_theme") ?? "classic")
    var p: AppPalette { AppThemes.by(themeKey) }

    // MARK: - URL 受控握手
    @Published var urlStage: String = ""
    @Published var urlMessage: String = ""
    @Published var urlCode: String = ""
    @Published var urlBlocked: Bool = false

    // MARK: - 登录（A2/A8/A9）
    @Published var loginTab: LoginTab = .flow
    @Published var account: String = ""
    @Published var password: String = ""
    @Published var rememberedAccount: String = UserDefaults.standard.string(forKey: "bris_last_account") ?? ""
    @Published var fixedNotice: String = ""
    @Published var verificationRequired: Bool = true
    @Published var selfieEnabled: Bool = false
    @Published var testMode: Bool = false
    @Published var cfgLoaded: Bool = false
    @Published var cfgError: String = ""
    @Published var slots: [RiderSlot] = []
    @Published var slotsLoading: Bool = false
    @Published var slotsError: String = ""
    @Published var roleBusy: Bool = false
    @Published var roleMessage: String = ""
    /// 非 nil 时弹出 A3 自拍弹窗（值为待核验花名）
    @Published var activeSelfieName: String? = nil

    // MARK: - 等待审核（A10）
    @Published var riderName: String = ""
    @Published var pendingStatus: String = ""
    @Published var pendingNote: String = ""
    @Published var pendingPhotoB64: String = ""
    @Published var pendingRow: [String: Any] = [:]
    @Published var pendingExpiresAt: Date? = nil
    @Published var pendingRemainingSeconds: Int = 0
    @Published var pendingPageMessage: String = ""
    @Published var deviceToken: String = ""
    @Published var deviceName: String = "iPhone"

    // MARK: - 主界面
    @Published var bundle: SBundle? = nil
    @Published var sync: SyncState = .ok
    @Published var lastRefresh: Date? = nil
    @Published var dutyBusy: Bool = false
    @Published var dutyBlockers: [SBlocker] = []
    @Published var dutyBlockDetail: String = ""
    @Published var showDutyBlock: Bool = false
    @Published var showTaskDonePrompt: Bool = false
    @Published var taskPhotoFilterMissing: Bool = false

    // MARK: - 定位（C4）
    @Published var locationSharing: Bool = false
    @Published var hasLocationFix: Bool = false
    @Published var myLat: Double = 0
    @Published var myLng: Double = 0
    @Published var myAcc: Double = 0
    @Published var locationAuthDenied: Bool = false
    @Published var locationPointsQueued: Int = 0

    // MARK: - 通知（D2）
    @Published var notificationsAuthorized: Bool = false

    // MARK: - 导航（2.3.0 交由 NavController）
    let nav = NavController()
    private var navCancellable: AnyCancellable? = nil

    // MARK: - 服务端规则 / 新订单横幅（2.3.0）
    @Published var rules: SRules = SRules.fallback
    @Published var rulesLoaded: Bool = false
    @Published var newOrderBanner: String? = nil
    @Published var lastFixAt: Date = .distantPast

    let client: CourierClient
    let locator = LocationTracker()
    let appVersion: String = "2.4.0"

    private var handshakeTask: Task<Void, Never>? = nil
    private var pendingTask: Task<Void, Never>? = nil
    private var mainTask: Task<Void, Never>? = nil
    private var slotsTask: Task<Void, Never>? = nil
    private var appActive = true
    private var taskDonePromptShown = false
    private var flushingProof = false
    private var flushingUndelivered = false
    private var flushingLocation = false
    private var lastLocationFlush = Date.distantPast
    private var locBuffer: [[String: Any]] = []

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
            userAgent: "BRIS-CourierApp/2.4.0 (BRISNative iOS)"
        )
        self.nav.model = self
        // NavController 的 @Published 变化转发为 AppModel 的 objectWillChange，驱动 Route/Nav 视图刷新
        self.navCancellable = nav.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }

        locator.onPoint = { [weak self] lat, lng, acc, speed, heading in
            DispatchQueue.main.async {
                self?.handleLocationPoint(lat: lat, lng: lng, acc: acc, speed: speed, heading: heading)
            }
        }
        NotificationManager.shared.refreshStatus { [weak self] ok in
            self?.notificationsAuthorized = ok
        }
    }

    // MARK: - 常用计算

    var orders: [SOrder] { bundle?.orders ?? [] }
    var cards: [STaskCard] { bundle?.taskCards() ?? [] }
    var duty: SDuty { bundle?.duty ?? SDuty(status: "offline", note: "") }
    var defaultCurrency: String { bundle?.defaultCurrency ?? "AUD" }
    var isFixedAccount: Bool { bundle?.isFixed ?? false }
    var serverDate: String { bundle?.serverDate ?? "" }
    var cookieCount: Int { Int(client.cookieCount) }

    func fmtMoney(_ amount: Double, _ currency: String = "") -> String {
        Money.fmt(amount, currency.isEmpty ? defaultCurrency : currency, fallback: defaultCurrency)
    }

    func cardForOrderNo(_ no: String) -> STaskCard? {
        guard !no.isEmpty else { return nil }
        return cards.first { $0.members.contains { $0.orderNo == no } || $0.rep.orderNo == no }
    }

    /// 自助接单开关以服务端 rules 为准，rules 未取到时回退 bundle.config
    var selfClaimEnabled: Bool { rules.selfClaimEnabled ?? bundle?.selfClaimEnabled ?? false }

    /// 仓库坐标：rules.warehouse 优先于 bundle.config.warehouse
    var warehouseCoords: (lat: Double, lng: Double, address: String) {
        if rules.hasWarehouse { return (rules.warehouseLat, rules.warehouseLng, rules.warehouseAddress) }
        return (bundle?.warehouseLat ?? 0, bundle?.warehouseLng ?? 0, bundle?.warehouseAddress ?? "")
    }

    /// 路线/导航起点：maxAge 秒内的本机定位，否则仓库坐标（与网页 15 分钟新鲜度一致）
    func freshFix(maxAge: TimeInterval = 900) -> (lat: Double, lng: Double, acc: Double, fresh: Bool) {
        if hasLocationFix && (myLat != 0 || myLng != 0) {
            if lastFixAt != .distantPast && Date().timeIntervalSince(lastFixAt) <= maxAge {
                return (myLat, myLng, myAcc, true)
            }
        }
        let wh = warehouseCoords
        return (wh.lat, wh.lng, 0, false)
    }

    /// 拉取 /api/courier/rules（含 navPolicy / location / dispatch / warehouse / traffic / arrivalNotice）
    func loadRulesIfNeeded() async {
        if rulesLoaded { return }
        await loadRules(force: false)
    }

    func loadRules(force: Bool) async {
        if phase != .main && bundle == nil { return }
        do {
            let text = try await client.getRaw(path: "rules", query: [:])
            let d = parseJsonDict(text)
            let root = jDict(d["rules"]).isEmpty ? d : jDict(d["rules"])
            rules = SRules(raw: root)
            rulesLoaded = true
            if !rules.locationEnabled && locationSharing {
                setLocationSharing(false)
            }
        } catch {
            if error.cStatus == 404 { rulesLoaded = true; return }
            _ = handleCommon(error)
        }
    }

    var roleNote: String {
        if !cfgError.isEmpty {
            return tr("身份核验配置加载失败，请检查网络后重试。", "身分核驗設定載入失敗，請檢查網路後重試。", "Failed to load verification settings. Check your network and try again.")
        }
        if !verificationRequired {
            return tr("当前无需身份核实，点击花名即可开始接单。", "目前無需身分核實，點擊花名即可開始接單。", "Verification is not required. Tap a name to start.")
        }
        if selfieEnabled {
            return tr("选择花名后需先拍一张自拍照，提交后由配单员核实；核实通过前请留在等待页面。",
                      "選擇花名後需先拍一張自拍照，提交後由配單員核實；核實通過前請留在等待頁面。",
                      "After choosing a name, take a selfie and submit it. Wait on the pending page until approved.")
        }
        return tr("选择花名后提交即可，等待配单员核实；核实通过前请留在等待页面。",
                  "選擇花名後提交即可，等待配單員核實；核實通過前請留在等待頁面。",
                  "Choose a name and submit. Wait on the pending page until approved.")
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
        mainTask?.cancel()
        slotsTask?.cancel()
        locator.stop()
        phase = .siteSelect
    }

    // MARK: - 网关授权握手

    func startHandshake() {
        handshakeTask?.cancel()
        urlBlocked = false
        urlCode = ""
        urlStage = "handshake"
        urlMessage = tr("正在连接站点…", "正在連線站點…", "Connecting to site…")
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
                    self.urlMessage = tr("已授权，正在进入…", "已授權，正在進入…", "Approved. Entering…")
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
                self.urlMessage = error.cMessage
            }
        }
    }

    /// 网关放行后：加载核验配置 → 判断固定账号会话 → 决定直接进主界面 / 登录页。
    func afterAccess() async {
        banner = nil
        pendingPageMessage = ""
        if !deviceToken.isEmpty, deviceName.isEmpty { deviceName = "iPhone" }
        await loadVerificationConfig()
        if !cfgError.isEmpty {
            phase = .login
            loginTab = .flow
            startSlotsPolling()
            return
        }
        do {
            let sess = try await client.fixedSession()
            if !sess.rider.isEmpty { riderName = sess.rider }
            if !sess.account.isEmpty {
                account = sess.account
                rememberAccount(sess.account)
            }
            if sess.isAuthenticated {
                stopSlotsPolling()
                await enterMain()
                return
            }
            if !sess.code.isEmpty, sess.code.hasPrefix("FIXED_") {
                fixedNotice = fixedSessionMessage(code: sess.code, detail: sess.detail,
                                                  retention: Int(sess.rememberHours) > 0 ? Int(sess.rememberHours) : (bundle?.fixedRetentionHours ?? 0))
                loginTab = .fixed
                account = rememberedAccount
                phase = .login
                return
            }
            if !sess.code.isEmpty, sess.code == "RIDER_SESSION_REPLACED" || sess.code == "RIDER_SESSION_EXPIRED" {
                banner = riderSessionMessage(code: sess.code, detail: sess.detail)
                phase = .login
                loginTab = .flow
                startSlotsPolling()
                return
            }
            phase = .login
            loginTab = .flow
            if !rememberedAccount.isEmpty { account = rememberedAccount }
            startSlotsPolling()
        } catch {
            if handleCommon(error) { return }
            banner = error.cMessage
            phase = .login
            loginTab = .flow
            startSlotsPolling()
        }
    }

    func loadVerificationConfig() async {
        do {
            let cfg = try await client.verificationConfig()
            verificationRequired = cfg.isVerificationRequired
            selfieEnabled = cfg.isSelfieEnabled
            testMode = cfg.isTestMode
            cfgLoaded = true
            cfgError = ""
        } catch {
            if error.cCode == "URL_ACCESS" {
                startHandshake()
                return
            }
            verificationRequired = false
            selfieEnabled = false
            cfgLoaded = false
            cfgError = error.cMessage
        }
    }

    func retryLoadConfig() async {
        cfgError = ""
        await loadVerificationConfig()
        if phase == .login && loginTab == .flow { await loadSlots() }
    }

    // MARK: - 固定账号登录（A1/A6/A7/A8）

    private func rememberAccount(_ acc: String) {
        let a = acc.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !a.isEmpty else { return }
        rememberedAccount = a
        UserDefaults.standard.set(a, forKey: "bris_last_account")
    }

    func doFixedLogin() async {
        let acc = account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if acc.isEmpty || password.isEmpty {
            banner = tr("请填写账号和密码", "請填寫帳號和密碼", "Enter account and password")
            return
        }
        if busy { return }
        busy = true
        banner = nil
        fixedNotice = ""
        defer { busy = false }
        do {
            let s = try await client.fixedLogin(account: acc, password: password, deviceToken: deviceToken, deviceLabel: deviceName)
            if !s.rider.isEmpty { riderName = s.rider }
            let savedAcc = s.account.isEmpty ? acc : s.account
            self.account = savedAcc
            rememberAccount(savedAcc)
            password = ""
            stopSlotsPolling()
            await enterMain()
        } catch {
            if handleCommon(error) { return }
            let sc = error.cServerCode
            if sc.hasPrefix("FIXED_") {
                fixedNotice = fixedSessionMessage(code: sc, detail: error.cMessage, retention: bundle?.fixedRetentionHours ?? 0)
                loginTab = .fixed
            } else {
                banner = error.cMessage
            }
        }
    }

    func switchLoginTab(_ tab: LoginTab) {
        loginTab = tab
        banner = nil
        if tab == .flow {
            if account.isEmpty, !rememberedAccount.isEmpty { account = rememberedAccount }
            startSlotsPolling()
        } else {
            stopSlotsPolling()
            if rememberedAccount.isEmpty == false { account = rememberedAccount }
        }
    }

    // MARK: - 花名轮询（A9）

    private func pollSeconds() -> UInt64 {
        UInt64(max(5, 10)) * 1_000_000_000
    }

    func startSlotsPolling() {
        slotsTask?.cancel()
        slotsTask = Task { [weak self] in
            guard let self = self else { return }
            await self.loadSlots()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled || self.phase != .login || self.loginTab != .flow { break }
                if !self.appActive { continue }
                await self.loadSlots(silent: true)
            }
        }
    }

    func stopSlotsPolling() {
        slotsTask?.cancel()
        slotsTask = nil
    }

    func loadSlots(silent: Bool = false) async {
        if !silent { slotsLoading = true }
        defer { if !silent { slotsLoading = false } }
        do {
            let av = try await client.riderAvailability()
            slots = av.riders
            slotsError = ""
        } catch {
            if error.cCode == "URL_ACCESS" { startHandshake(); return }
            if !silent { slotsError = error.cMessage }
        }
    }

    private func occupiedMessage(_ slot: RiderSlot) -> String {
        if slot.occupiedBy == "active" || slot.state == "active" {
            return tr("「\(slot.name)」已被其他设备在线占用，请等待释放或联系管理员。",
                      "「\(slot.name)」已被其他裝置線上佔用，請等待釋放或聯絡管理員。",
                      "\(slot.name) is in use on another device. Wait for it to be released or contact the admin.")
        }
        if slot.remainingSeconds > 0 {
            return tr("「\(slot.name)」正在等待其他设备审核（约剩 \(slot.remainingSeconds) 秒），请稍后再试。",
                      "「\(slot.name)」正在等待其他裝置審核（約剩 \(slot.remainingSeconds) 秒），請稍後再試。",
                      "\(slot.name) is pending on another device (about \(slot.remainingSeconds)s left). Try again later.")
        }
        return tr("「\(slot.name)」已被其他设备占用，请稍后再试。",
                  "「\(slot.name)」已被其他裝置佔用，請稍後再試。",
                  "\(slot.name) is occupied by another device. Try again later.")
    }

    /// 点击花名卡片（A4/A9）
    func selectSlot(_ slot: RiderSlot) {
        if roleBusy { return }
        roleMessage = ""
        if !cfgError.isEmpty {
            roleMessage = tr("身份核验配置加载失败，请检查网络后重试。", "身分核驗設定載入失敗，請檢查網路後重試。", "Failed to load verification settings. Check your network and try again.")
            Task { await retryLoadConfig() }
            return
        }
        if !slot.isAvailable && !slot.isMine && slot.state != "self" {
            roleMessage = occupiedMessage(slot)
            Task { await loadSlots(silent: true) }
            return
        }
        let name = slot.name
        guard !name.isEmpty else { return }
        Task { await beginRole(name) }
    }

    private func beginRole(_ name: String) async {
        roleBusy = true
        defer { roleBusy = false }
        // 1. 先查服务端是否已有本设备的核验记录
        if let st = try? await client.verificationStatus(), st.isFound || !st.status.isEmpty {
            if st.status == "approved" && (st.riderName.isEmpty || st.riderName == name) {
                riderName = name
                await enterMain()
                return
            }
            if st.status == "pending" && (st.riderName.isEmpty || st.riderName == name) {
                riderName = name
                enterPending(st)
                return
            }
        }
        // 2. 按配置分流：需要自拍 → 打开自拍弹窗；否则直接提交
        if verificationRequired && selfieEnabled {
            activeSelfieName = name
            return
        }
        await sendRoleRequest(name: name, photoData: "")
    }

    func cancelSelfie() {
        activeSelfieName = nil
        roleMessage = tr("已取消，请重新选择代号", "已取消，請重新選擇代號", "Cancelled. Choose a name again.")
    }

    func confirmSelfie(_ image: UIImage) {
        guard let name = activeSelfieName else { return }
        guard let dataUrl = ImageUtil.dataUrl(image, maxSide: 1280, quality: 0.7) else {
            banner = tr("照片处理失败，请重拍", "照片處理失敗，請重拍", "Failed to process photo. Take another.")
            return
        }
        activeSelfieName = nil
        Task { await sendRoleRequest(name: name, photoData: dataUrl) }
    }

    private func sendRoleRequest(name: String, photoData: String) async {
        roleBusy = true
        banner = nil
        roleMessage = ""
        defer { roleBusy = false }
        do {
            let st = try await client.submitVerification(
                deviceToken: deviceToken,
                riderName: name,
                deviceLabel: deviceName,
                photoDataUrl: photoData,
                force: false
            )
            riderName = name
            if st.status == "approved" || st.status == "active" || st.status == "issued" {
                await enterMain()
                return
            }
            var fresh = st
            if let f = try? await client.verificationStatus(), f.isFound || !f.status.isEmpty {
                fresh = f
            }
            if fresh.status == "approved" || fresh.status == "active" || fresh.status == "issued" {
                await enterMain()
                return
            }
            enterPending(fresh)
        } catch {
            if handleCommon(error) { return }
            banner = error.cMessage
        }
    }

    // MARK: - 等待审核（A10）

    private func enterPending(_ st: VerificationStatus) {
        pendingStatus = st.status.isEmpty ? "pending" : st.status
        pendingNote = st.note
        pendingPageMessage = ""
        let row = parseJsonDict(st.rawJson)
        pendingRow = row
        pendingExpiresAt = parseIsoDate(st.expiresAt)
        pendingPhotoB64 = ""
        if !jStr(row["photo_path"]).isEmpty || st.id.isEmpty == false {
            Task { await loadPendingPhoto() }
        }
        taskDonePromptShown = false
        stopSlotsPolling()
        phase = .pending
        startPendingPoll()
    }

    func loadPendingPhoto() async {
        do {
            let b64 = try await client.getBase64(
                path: "verification-photo",
                query: ["t": "\(Int(Date().timeIntervalSince1970 * 1000))"]
            )
            if !b64.isEmpty { pendingPhotoB64 = b64 }
        } catch {
            // 没照片时不显示
        }
    }

    func startPendingPoll() {
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            guard let self = self else { return }
            while !Task.isCancelled {
                await self.checkPendingOnce()
                if self.phase != .pending { break }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled || self.phase != .pending { break }
                if !self.appActive { continue }
            }
        }
    }

    func checkPendingOnce() async {
        if let exp = pendingExpiresAt {
            pendingRemainingSeconds = max(0, Int(exp.timeIntervalSinceNow))
        }
        do {
            let st = try await client.verificationStatus()
            let row = parseJsonDict(st.rawJson)
            let s = st.status
            if !row.isEmpty { pendingRow = row }
            if !st.note.isEmpty { pendingNote = st.note }
            if !st.expiresAt.isEmpty { pendingExpiresAt = parseIsoDate(st.expiresAt) }
            if let exp = pendingExpiresAt {
                pendingRemainingSeconds = max(0, Int(exp.timeIntervalSinceNow))
            }
            if !jStr(row["photo_path"]).isEmpty && pendingPhotoB64.isEmpty {
                await loadPendingPhoto()
            }
            if s.isEmpty {
                // 记录已被清理：尝试直接进主界面，不行再回退
                if let b = try? await client.bundle(), !b.rider.isEmpty {
                    applyBundle(b)
                    pendingTask?.cancel()
                    await enterMainAfterBundle(b)
                    return
                }
                pendingTask?.cancel()
                pendingPageMessage = tr("未找到核实请求，请重新选择", "未找到核實請求，請重新選擇", "Verification request not found. Please choose again.")
                backToLoginFlow()
                return
            }
            if s == "approved" || s == "active" || s == "issued" {
                pendingTask?.cancel()
                await enterMainFromPending()
                return
            }
            if s == "rejected" {
                pendingTask?.cancel()
                pendingPageMessage = tr("身份未通过核实，请重新选择", "身分未通過核實，請重新選擇", "Verification rejected. Please choose again.")
                backToLoginFlow()
                return
            }
            if s == "expired" || s == "denied" || s == "revoked" {
                pendingTask?.cancel()
                pendingPageMessage = verificationEndedMessage(status: s, note: st.note)
                backToLoginFlow()
                return
            }
            pendingStatus = s
        } catch {
            if error.cCode == "URL_ACCESS" { startHandshake(); return }
            if error.cCode == "SESSION" || error.cCode == "SUSPENDED" {
                handleSessionEnded(error)
            }
        }
    }

    private func verificationEndedMessage(status: String, note: String) -> String {
        let n = note
        if n.contains("3 分钟") || n.contains("3分钟") || n.contains("3 分鐘") || n.contains("等待超时") || n.contains("超时") {
            return tr("验证等待已超过 3 分钟，花名占用已自动释放，请重新点击花名发起验证。",
                      "驗證等待已超過 3 分鐘，花名佔用已自動釋放，請重新點擊花名發起驗證。",
                      "Verification timed out after 3 minutes and the name was released. Tap the name to try again.")
        }
        if n.contains("其他设备") || n.contains("其他裝置") || n.contains("another") {
            return tr("该花名已在其他设备通过验证，当前设备已退出。如是你本人，请在当前设备重新发起验证。",
                      "該花名已在其他裝置通過驗證，目前裝置已退出。如是本人，請在目前裝置重新發起驗證。",
                      "This name was approved on another device and this device has been signed out. If this is you, verify again here.")
        }
        if n.contains("心跳") || n.contains("heartbeat") || n.contains("3 小时") || n.contains("3小时") {
            return tr("超过 3 小时未收到心跳，花名占用已自动释放，请重新点击花名核实。",
                      "超過 3 小時未收到心跳，花名佔用已自動釋放，請重新點擊花名核實。",
                      "No heartbeat for over 3 hours, so the name was released. Tap the name to verify again.")
        }
        if n.contains("完成") || n.contains("complete") {
            return tr("本次配送任务已全部完成，登录已自动注销。请重新点击花名并自拍核实。",
                      "本次配送任務已全部完成，登入已自動註銷。請重新點擊花名並自拍核實。",
                      "All deliveries are complete and you were signed out. Tap a name and take a selfie to verify again.")
        }
        if !n.isEmpty { return n }
        return tr("花名核实已失效，请重新选择花名。", "花名核實已失效，請重新選擇花名。", "Verification expired. Please choose a name again.")
    }

    /// 等待页「返回重选」（与网页一致：通知服务端重置本设备身份并回到花名页）
    func returnToRoleSelect() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingStatus = ""
        pendingNote = ""
        pendingPageMessage = ""
        pendingPhotoB64 = ""
        pendingExpiresAt = nil
        let keep = pendingPageMessage
        backToLoginFlow()
        roleMessage = keep
        Task { _ = try? await client.resetIdentity() }
    }

    /// 等待页「重新发起核实」（重置身份后用当前花名重新提交）
    private func backToLoginFlow() {
        pendingTask?.cancel()
        pendingTask = nil
        bundle = nil
        loginTab = .flow
        phase = .login
        startSlotsPolling()
    }

    // MARK: - 进入主界面

    private func enterMainAfterBundle(_ b: BundleData) async {
        applyBundle(b)
        phase = .main
        activeTab = 0
        stopPendingTask()
        await loadRules(force: true)
        nav.resetResumeFlag()
        startMainLoop()
        restoreLocationSharing()
        Task { await flushProofQueue() }
        Task { await flushQueuedUndelivered() }
        NotificationManager.shared.requestPermission { [weak self] ok in
            self?.notificationsAuthorized = ok
        }
        await flushLocation(force: true)
        await nav.restoreIfNeeded()
    }

    func enterMain() async {
        do {
            let b = try await client.bundle()
            await enterMainAfterBundle(b)
        } catch {
            if handleCommon(error) { return }
            banner = error.cMessage
            phase = .login
            loginTab = .flow
            startSlotsPolling()
        }
    }

    private func enterMainFromPending() async {
        do {
            let b = try await client.bundle()
            await enterMainAfterBundle(b)
        } catch {
            if handleCommon(error) { return }
            // 尚未生效，下一轮继续
        }
    }

    private func stopPendingTask() {
        pendingTask?.cancel()
        pendingTask = nil
    }

    // MARK: - bundle 应用与轮询（A12/A13）

    func applyBundle(_ b: BundleData) {
        let oldCards = bundle?.orders ?? []
        let oldHadOpen = bundle?.taskState?.hasOpen ?? false
        let oldUnfinishedNos = Set(oldCards.filter { !$0.isFinished }.map { $0.orderNo })
        let parsed = SBundle(rawJson: b.rawJson, fixedRetentionHours: Int(b.fixedRetentionHours))
        bundle = parsed
        if !parsed.rider.isEmpty { riderName = parsed.rider }
        sync = .ok
        lastRefresh = Date()

        // D2 新订单提醒
        if !oldCards.isEmpty {
            let fresh = parsed.orders.filter { !$0.isFinished && !$0.isHistoric && !$0.isFuture && !oldUnfinishedNos.contains($0.orderNo) }
            if !fresh.isEmpty {
                let names = fresh.prefix(3).map { o -> String in
                    let who = o.customerName.isEmpty ? o.orderNo : o.customerName
                    return o.suburb.isEmpty ? who : (who + " " + o.suburb)
                }.joined(separator: " / ")
                let body = tr("新增 \(fresh.count) 单：\(names)", "新增 \(fresh.count) 單：\(names)", "\(fresh.count) new order(s): \(names)")
                NotificationManager.shared.notifyNewOrders(count: fresh.count, body: body)
                newOrderBanner = body
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                    if self?.newOrderBanner == body { self?.newOrderBanner = nil }
                }
            }
        }
        // A12 任务全部完成询问
        if let ts = parsed.taskState {
            if oldHadOpen && !ts.hasOpen && !taskDonePromptShown && oldCards.contains(where: { !$0.isFinished }) {
                taskDonePromptShown = true
                showTaskDonePrompt = true
            }
            if ts.hasOpen { taskDonePromptShown = false }
        }
    }

    func startMainLoop() {
        mainTask?.cancel()
        mainTask = Task { [weak self] in
            guard let self = self else { return }
            var sinceHb = 0.0
            var sinceRefresh = 0.0
            while !Task.isCancelled && self.phase == .main {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled || self.phase != .main { break }
                if !self.appActive { continue }
                let hb = Double(max(15, self.bundle?.heartbeatSeconds ?? 60))
                let rf = Double(max(10, self.bundle?.refreshSeconds ?? 20))
                sinceHb += 1
                sinceRefresh += 1
                if sinceHb >= hb {
                    sinceHb = 0
                    await self.sendHeartbeat()
                }
                if sinceRefresh >= rf {
                    sinceRefresh = 0
                    await self.refreshBundle(silent: true)
                }
                self.nav.tick()
                // 注：切后台时主循环暂停（iOS 后台限制），前台恢复后由 onAppActive 立即刷新并继续 nav.tick
                await self.flushProofQueue()
                await self.flushQueuedUndelivered()
                await self.flushLocation(force: false)
                self.locationTick()
            }
        }
    }

    func stopMainLoop() {
        mainTask?.cancel()
        mainTask = nil
    }

    private func sendHeartbeat() async {
        do {
            _ = try await client.heartbeat()
        } catch {
            if handleCommon(error) { return }
        }
    }

    func refreshBundle(silent: Bool = false) async {
        if phase != .main { return }
        if !silent { sync = .syncing }
        do {
            let b = try await client.bundle()
            applyBundle(b)
        } catch {
            if handleCommon(error) { return }
            sync = .failed(error.cMessage)
            if !silent { banner = error.cMessage }
        }
    }

    /// A13 切回前台：立即刷新 + 心跳 + 重拉花名/待审核
    func onAppActive() {
        appActive = true
        if bundle != nil { restoreLocationSharing() }
        switch phase {
        case .main:
            Task {
                await sendHeartbeat()
                await refreshBundle(silent: true)
                await flushLocation(force: true)
            }
        case .pending:
            startPendingPoll()
        case .login:
            if loginTab == .flow {
                Task { await loadVerificationConfig(); startSlotsPolling() }
            }
        default:
            break
        }
    }

    func onAppBackground() {
        appActive = false
    }

    // MARK: - 上线 / 下线（B4）

    func toggleDuty() async {
        if dutyBusy { return }
        let d = duty
        if d.isSuspended {
            banner = tr("账号已被后台暂停接单，请联系配单员恢复。", "帳號已被後台暫停接單，請聯絡配單員恢復。", "Your account is suspended. Contact the dispatcher.")
            return
        }
        dutyBusy = true
        banner = nil
        defer { dutyBusy = false }
        do {
            if d.isOnline {
                _ = try await client.dutyOff()
                dutyBlockers = []
                showDutyBlock = false
                banner = tr("已下线，不会收到新派单；登录状态已保留。", "已下線，不會收到新派單；登入狀態已保留。", "Offline. No new orders; you stay signed in.")
            } else {
                _ = try await client.dutyOn()
                banner = tr("已上线，开始接收新派单。", "已上線，開始接收新派單。", "Online. Receiving new orders.")
            }
            await refreshBundle(silent: true)
        } catch {
            if handleCommon(error) { return }
            if error.cStatus == 409 || error.cServerCode == "DUTY_OFFLINE_BLOCKED" {
                let body = parseJsonDict(error.cRawBody)
                let blockers = jArr(body["blockers"]).map { b -> SBlocker in
                    let bd = jDict(b)
                    return SBlocker(code: jStr(bd["code"]), message: jStr(bd["message"]))
                }
                if !blockers.isEmpty {
                    dutyBlockers = blockers
                    let detail = jStr(body["detail"])
                    dutyBlockDetail = detail.isEmpty ? error.cMessage : detail
                    showDutyBlock = true
                    return
                }
            }
            banner = error.cMessage
            if error.cStatus == 403 || error.cServerCode == "COURIER_SUSPENDED" {
                await refreshBundle(silent: true)
            }
        }
    }

    // MARK: - 取货（B5/B6）

    private func primaryOf(_ card: STaskCard) -> SOrder? {
        if let p = card.pkg, let o = bundle?.primaryOrder(of: p) { return o }
        return card.members.first ?? card.rep
    }

    func pickupCard(_ card: STaskCard) async -> (Bool, String) {
        guard let primary = primaryOf(card) else { return (false, tr("订单数据缺失", "訂單資料缺失", "Order data missing")) }
        do {
            let r = try await client.pickupCommand(packageNo: "", orderNo: primary.orderNo)
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? tr("取货成功", "取貨成功", "Picked up") : r.message)
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    func pickupBatch(_ cards: [STaskCard]) async -> (Bool, String) {
        var ids: [String] = []
        for c in cards {
            guard let primary = primaryOf(c) else { continue }
            if c.pkg?.canPickup ?? (primary.status == "assigned" || primary.status == "packing") {
                if !ids.contains(primary.orderNo) { ids.append(primary.orderNo) }
            }
        }
        if ids.isEmpty { return (false, tr("没有可取的包裹", "沒有可取的包裹", "No packages to pick up")) }
        do {
            let r = try await client.pickupBatch(orderNos: ids)
            await refreshBundle(silent: true)
            let d = parseJsonDict(r.rawJson)
            let picked = jStrings(d["pickedOrders"]).count + jStrings(d["pickedOrderNos"]).count
            let failed = jArr(d["failedOrders"]).count + jArr(d["failed"]).count
            var msg = r.message
            if msg.isEmpty {
                if picked > 0 || failed > 0 {
                    msg = tr("已取货 \(picked) 单", "已取貨 \(picked) 單", "Picked up \(picked) order(s)")
                    if failed > 0 { msg += tr("，失败 \(failed) 单", "，失敗 \(failed) 單", ", \(failed) failed") }
                } else {
                    msg = tr("批量取货已提交", "批量取貨已提交", "Batch pickup submitted")
                }
            }
            return (true, msg)
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    /// 测试模式候选（与网页 testPickupCandidates 一致）：cfg.testMode、非次日、无任何 packing、存在 assigned 的包裹
    func testPickupCandidates() -> [STaskCard] {
        guard bundle?.isTestMode == true else { return [] }
        return cards.filter { c in !c.isFuture && !c.isHistoric && !c.anyPacking && c.anyAssigned }
    }

    func pickupAll() async -> (Bool, String) {
        let targets = testPickupCandidates()
        if targets.isEmpty { return (false, tr("测试模式：暂无待取货包裹", "測試模式：暫無待取貨包裹", "Test mode: nothing to pick up")) }
        var okPkg = 0
        var okOrders = 0
        var failPkg = 0
        var lastErr = ""
        for c in targets {
            let pk = c.pkg
            let pno = pk?.packageNo ?? c.rep.packageNo
            let assigned = c.members.filter { $0.status == "assigned" }.count
            do {
                if !pno.isEmpty {
                    let r = try await client.pickupCommand(packageNo: pno, orderNo: "")
                    let d = parseJsonDict(r.rawJson)
                    okOrders += jInt(d["pickedCount"]) > 0 ? jInt(d["pickedCount"]) : max(1, assigned)
                } else {
                    let r = try await client.pickupCommand(packageNo: "", orderNo: c.rep.orderNo)
                    let d = parseJsonDict(r.rawJson)
                    okOrders += jInt(d["pickedCount"]) > 0 ? jInt(d["pickedCount"]) : max(1, assigned)
                }
                okPkg += 1
            } catch {
                if handleCommon(error) { return (false, error.cMessage) }
                failPkg += 1
                lastErr = error.cMessage
            }
        }
        await refreshBundle(silent: true)
        if okOrders > 0 || failPkg == 0 {
            var msg = tr("已一键取货：\(okPkg) 包 / \(okOrders) 单", "已一鍵取貨：\(okPkg) 包 / \(okOrders) 單", "Picked up all: \(okPkg) pkg / \(okOrders) order(s)")
            if failPkg > 0 {
                msg += tr("，失败 \(failPkg) 包", "，失敗 \(failPkg) 包", " · \(failPkg) pkg failed")
                if !lastErr.isEmpty { msg += "（\(lastErr)）" }
            }
            return (true, msg)
        }
        return (false, tr("一键取货失败：\(failPkg) 包，请刷新重试", "一鍵取貨失敗：\(failPkg) 包，請重新整理重試", "Pick up all failed: \(failPkg) pkg — please refresh and retry") + (lastErr.isEmpty ? "" : "（\(lastErr)）"))
    }

    func pickupByCode(_ code: String) async -> ScanResultInfo {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return ScanResultInfo(ok: false, message: tr("扫码内容为空", "掃碼內容為空", "Empty code"), data: [:], errorCode: "EMPTY") }
        do {
            let r = try await client.pickupByCode(scanned: c)
            await refreshBundle(silent: true)
            let d = parseJsonDict(r.rawJson)
            let msg = r.message.isEmpty ? tr("取货成功", "取貨成功", "Picked up") : r.message
            return ScanResultInfo(ok: true, message: msg, data: d, errorCode: "")
        } catch {
            if handleCommon(error) { return ScanResultInfo(ok: false, message: error.cMessage, data: [:], errorCode: error.cServerCode.isEmpty ? error.cCode : error.cServerCode) }
            return ScanResultInfo(ok: false, message: error.cMessage, data: parseJsonDict(error.cRawBody), errorCode: error.cServerCode.isEmpty ? error.cCode : error.cServerCode)
        }
    }

    // MARK: - 到达（B9）

    func arriveCard(_ card: STaskCard) async -> (Bool, String) {
        guard let primary = primaryOf(card) else { return (false, tr("订单数据缺失", "訂單資料缺失", "Order data missing")) }
        return await arrive(orderNo: primary.orderNo)
    }

    func arrive(orderNo: String) async -> (Bool, String) {
        locator.requestOnce()
        let has = hasLocationFix
        do {
            let r = try await client.arrive(
                orderNo: orderNo,
                hasLocation: has,
                lat: myLat,
                lng: myLng,
                accuracy: myAcc
            )
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? tr("已到达", "已到達", "Arrived") : r.message)
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    // MARK: - 送达（B7）

    func deliverCard(card: STaskCard, handover: String, note: String, deliveryPhotos: [String], cashPhotos: [String]) async -> (Bool, String) {
        let pk = card.pkg
        guard let primary = primaryOf(card) else { return (false, tr("订单数据缺失", "訂單資料缺失", "Order data missing")) }
        let orderNo = pk?.primaryOrderNo.isEmpty == false ? (pk?.primaryOrderNo ?? primary.orderNo) : primary.orderNo
        let packageNo = pk?.packageNo ?? primary.packageNo
        do {
            let r = try await client.deliverPackage(
                orderNo: orderNo,
                packageNo: packageNo,
                handover: handover,
                note: note,
                deliveryPhotos: deliveryPhotos,
                cashPhotos: cashPhotos
            )
            await refreshBundle(silent: true)
            return (true, r.message.isEmpty ? tr("已送达", "已送達", "Delivered") : r.message)
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    /// B11 补传凭证：proof-batch（不改订单状态）；网络失败进入本地补传队列
    func addProofs(card: STaskCard, deliveryPhotos: [String], cashPhotos: [String], handover: String, note: String) async -> (Bool, String) {
        let pk = card.pkg
        let orderNo = pk?.primaryOrderNo.isEmpty == false ? (pk?.primaryOrderNo ?? card.rep.orderNo) : card.rep.orderNo
        let packageNo = pk?.packageNo ?? card.rep.packageNo
        var photos: [[String: Any]] = []
        for d in deliveryPhotos {
            var item: [String: Any] = ["data": d, "kind": "delivery"]
            var n = handover.isEmpty ? "" : tr("交付场景：\(handover)", "交付場景：\(handover)", "Handover: \(handover)")
            if !note.isEmpty { n += (n.isEmpty ? "" : " · ") + note }
            if !n.isEmpty { item["note"] = n }
            photos.append(item)
        }
        for c in cashPhotos {
            var item: [String: Any] = ["data": c, "kind": "cash"]
            var n = tr("现金收款凭证", "現金收款憑證", "Cash payment proof")
            if !note.isEmpty { n += " · " + note }
            item["note"] = n
            photos.append(item)
        }
        if photos.isEmpty { return (false, tr("请先拍照", "請先拍照", "Take a photo first")) }
        do {
            try await sendProofBatch(orderNo: orderNo, packageNo: packageNo, photos: photos)
            await refreshBundle(silent: true)
            return (true, tr("已补传 \(photos.count) 张照片", "已補傳 \(photos.count) 張照片", "Uploaded \(photos.count) photo(s)"))
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            if error.cCode == "NETWORK" || error.cRetryable {
                enqueueProof(orderNo: orderNo, packageNo: packageNo, photos: photos)
                return (true, tr("网络暂不可用，已加入补传队列，联网后自动上传（\(photos.count) 张）", "網路暫不可用，已加入補傳佇列，聯網後自動上傳（\(photos.count) 張）", "Network unavailable. Added \(photos.count) photo(s) to upload queue."))
            }
            return (false, error.cMessage)
        }
    }

    private func sendProofBatch(orderNo: String, packageNo: String, photos: [[String: Any]]) async throws {
        var idx = 0
        while idx < photos.count {
            let chunk = Array(photos[idx..<min(idx + 12, photos.count)])
            var body: [String: Any] = ["orderNo": orderNo, "photos": chunk]
            if !packageNo.isEmpty { body["packageNo"] = packageNo }
            _ = try await client.postJson(path: "proof-batch", bodyJson: jsonString(body))
            idx += 12
        }
    }

    // MARK: - 本地补传队列（B7 失败进本地队列）

    private var proofQueueKey: String { "bris_proof_queue:\(scopeKey):\(riderName)" }

    private func loadProofQueue() -> [[String: Any]] {
        let s = UserDefaults.standard.string(forKey: proofQueueKey) ?? ""
        if s.isEmpty { return [] }
        guard let d = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: d, options: []) as? [[String: Any]] else { return [] }
        return arr
    }

    private func saveProofQueue(_ arr: [[String: Any]]) {
        UserDefaults.standard.set(jsonString(arr), forKey: proofQueueKey)
    }

    private func enqueueProof(orderNo: String, packageNo: String, photos: [[String: Any]]) {
        var q = loadProofQueue()
        q.append(["orderNo": orderNo, "packageNo": packageNo, "photos": photos])
        let cap = max(1, rules.proofQueueMax)
        if q.count > cap { q.removeFirst(q.count - cap) }
        saveProofQueue(q)
    }

    var proofQueueCount: Int { loadProofQueue().count }

    func flushProofQueue() async {
        if flushingProof || phase != .main || !appActive { return }
        var q = loadProofQueue()
        if q.isEmpty { return }
        flushingProof = true
        defer { flushingProof = false }
        var changed = false
        while !q.isEmpty {
            let head = q[0]
            let orderNo = jStr(head["orderNo"])
            let packageNo = jStr(head["packageNo"])
            let photos = jArr(head["photos"]).map { jDict($0) }
            do {
                try await sendProofBatch(orderNo: orderNo, packageNo: packageNo, photos: photos)
                q.removeFirst()
                changed = true
                saveProofQueue(q)
            } catch {
                if handleCommon(error) { break }
                break
            }
        }
        if changed { await refreshBundle(silent: true) }
    }

    // MARK: - 未送达（B8）

    private var undelivQueueKey: String { "bris_undelivered_queue:\(scopeKey):\(riderName)" }

    private func loadUndelivQueue() -> [String] {
        UserDefaults.standard.stringArray(forKey: undelivQueueKey) ?? []
    }

    private func saveUndelivQueue(_ arr: [String]) {
        UserDefaults.standard.set(arr, forKey: undelivQueueKey)
    }

    var undeliveredQueueCount: Int { loadUndelivQueue().count }

    func undeliverCard(card: STaskCard, reason: String, note: String, photoDataUrl: String) async -> (Bool, String) {
        guard let primary = primaryOf(card) else { return (false, tr("订单数据缺失", "訂單資料缺失", "Order data missing")) }
        let pk = card.pkg
        let orderNo = pk?.primaryOrderNo.isEmpty == false ? (pk?.primaryOrderNo ?? primary.orderNo) : primary.orderNo
        let packageNo = pk?.packageNo ?? primary.packageNo
        let reasonText = reason.isEmpty ? tr("其他", "其他", "Other") : reason
        // P1-21 备注截断 300 字（与网页一致）
        let noteText = String(note.prefix(300))
        var photoFailNote = ""

        var photoProofId = ""
        if !photoDataUrl.isEmpty {
            do {
                let r = try await client.uploadProof(
                    orderNo: orderNo,
                    packageNo: packageNo,
                    data: photoDataUrl,
                    note: tr("未交付现场：", "未交付現場：", "Undelivered scene: ") + reasonText + (noteText.isEmpty ? "" : " · " + noteText),
                    kind: "attempt"
                )
                let d = parseJsonDict(r.rawJson)
                photoProofId = jStr(d["id"]).isEmpty ? jStr(jDict(d["proof"])["id"]) : jStr(d["id"])
            } catch {
                if handleCommon(error) { return (false, error.cMessage) }
                // 网页一致：现场照上传失败不阻塞暂缓，但提示并继续
                photoFailNote = tr("现场照上传失败，已继续暂缓", "現場照上傳失敗，已繼續暫緩", "Scene photo upload failed; continuing to defer")
            }
        }

        // P1-21 等待本机定位（最多约 1.2s），拿到最新点再提交
        if !hasLocationFix || Date().timeIntervalSince(lastFixAt) > 30 {
            locator.requestOnce()
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
        let has = hasLocationFix
        let lat = myLat, lng = myLng, acc = myAcc
        let attemptId = "UD-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(6).lowercased())"
        var payload: [String: Any] = [
            "orderNo": orderNo,
            "reason": reasonText,
            "note": noteText,
            "clientAttemptId": attemptId,
        ]
        if !packageNo.isEmpty { payload["packageNo"] = packageNo }
        if has {
            payload["lat"] = lat
            payload["lng"] = lng
            if acc > 0 { payload["accuracy"] = acc }
        }
        if !photoProofId.isEmpty { payload["photoProofId"] = photoProofId }
        let bodyJson = jsonString(payload)
        do {
            _ = try await client.postJson(path: "package/undelivered", bodyJson: bodyJson)
            await refreshBundle(silent: true)
            let okMsg = tr("已提交暂缓", "已提交暫緩", "Marked as undelivered")
            return (true, photoFailNote.isEmpty ? okMsg : okMsg + "（\(photoFailNote)）")
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            if error.cCode == "NETWORK" || error.cRetryable {
                enqueueUndelivered(bodyJson: bodyJson, attemptId: attemptId)
                let qmsg = tr("网络暂不可用，已加入待同步队列，联网后自动提交", "網路暫不可用，已加入待同步佇列，聯網後自動提交", "Network unavailable. Added to queue and will be submitted automatically.")
                return (true, photoFailNote.isEmpty ? qmsg : qmsg + "（\(photoFailNote)）")
            }
            return (false, error.cMessage)
        }
    }

    /// P1-22 暂缓队列：按 clientAttemptId 去重 + 按 rules.undeliveredQueueMax 截断
    private func enqueueUndelivered(bodyJson: String, attemptId: String) {
        var q = loadUndelivQueue()
        if q.contains(bodyJson) { return }
        let parsed = parseJsonDict(bodyJson)
        let exists = q.contains { parseJsonDict($0)["clientAttemptId"] as? String == attemptId }
        if exists { return }
        _ = parsed
        q.append(bodyJson)
        let cap = max(1, rules.undeliveredQueueMax)
        if q.count > cap { q.removeFirst(q.count - cap) }
        saveUndelivQueue(q)
    }

    func flushQueuedUndelivered() async {
        if flushingUndelivered || phase != .main || !appActive { return }
        var q = loadUndelivQueue()
        if q.isEmpty { return }
        flushingUndelivered = true
        defer { flushingUndelivered = false }
        var changed = false
        while !q.isEmpty {
            let body = q[0]
            do {
                _ = try await client.postJson(path: "package/undelivered", bodyJson: body)
                q.removeFirst()
                changed = true
                saveUndelivQueue(q)
            } catch {
                if handleCommon(error) { break }
                break
            }
        }
        if changed { await refreshBundle(silent: true) }
    }

    // MARK: - 凭证图片（B11）

    func loadProofImageBase64(id: String) async -> String? {
        if id.isEmpty { return nil }
        do {
            let b64 = try await client.getBase64(path: "proof-image", query: ["id": id])
            return b64.isEmpty ? nil : b64
        } catch {
            return nil
        }
    }

    // MARK: - 定位采集与上报（C4）

    /// 站点 + 商户(owner) 隔离键，避免不同站点/商户同名骑手串用定位缓冲与开关
    private var scopeKey: String {
        "\(client.baseUrl)|\(bundle?.ownerId ?? "")"
    }
    private var locSharePrefKey: String { "bris_loc_share_on:\(scopeKey):\(riderName)" }
    private var locBufKey: String { "bris_loc_buf:\(scopeKey):\(riderName)" }

    func restoreLocationSharing() {
        guard !riderName.isEmpty else { return }
        locationSharing = UserDefaults.standard.bool(forKey: locSharePrefKey)
        if !rules.locationEnabled {
            // 服务端关闭实时定位：强制关闭（P0-12）
            if locationSharing {
                locationSharing = false
            }
            locator.stop()
            return
        }
        if locBuffer.isEmpty {
            let s = UserDefaults.standard.string(forKey: locBufKey) ?? ""
            if !s.isEmpty, let d = s.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: d, options: []) as? [[String: Any]] {
                locBuffer = arr
                locationPointsQueued = arr.count
            }
        }
        if locationSharing {
            locator.start()
        } else {
            locator.stop()
        }
    }

    func setLocationSharing(_ on: Bool) {
        if on && !rules.locationEnabled {
            banner = tr("当前站点已关闭实时定位，无法开启位置共享", "目前站點已關閉即時定位，無法開啟位置共享", "Location sharing is disabled for this site")
            locationSharing = false
            locator.stop()
            return
        }
        locationSharing = on
        if !riderName.isEmpty {
            UserDefaults.standard.set(on, forKey: locSharePrefKey)
        }
        if on {
            locator.start()
            locator.requestOnce()
        } else {
            locator.stop()
            Task { await flushLocation(force: true) }
        }
    }

    private var lastLocationSampleAt: Date = .distantPast

    private func handleLocationPoint(lat: Double, lng: Double, acc: Double, speed: Double, heading: Double) {
        myLat = lat
        myLng = lng
        myAcc = acc
        hasLocationFix = true
        lastFixAt = Date()
        locationAuthDenied = false
        // 导航引擎始终吃点（即使未开启位置共享，导航期间也会自动打开共享）
        nav.onLocation(lat: lat, lng: lng, acc: acc, speed: speed, heading: heading)
        guard locationSharing, rules.locationEnabled else { return }
        appendLocationPoint(lat: lat, lng: lng, acc: acc, speed: speed, heading: heading, dedupeMeters: 8)
    }

    /// 追加一个轨迹点（按 rules.locationQueueMax 截断缓冲）
    private func appendLocationPoint(lat: Double, lng: Double, acc: Double, speed: Double, heading: Double, dedupeMeters: Double) {
        let now = Date()
        if dedupeMeters > 0, let last = locBuffer.last {
            let lastLat = jDbl(last["lat"])
            let lastLng = jDbl(last["lng"])
            let dist = hypot(lat - lastLat, lng - lastLng) * 111_000.0
            if dist < dedupeMeters { return }
        }
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime]
        var pt: [String: Any] = [
            "clientPointId": UUID().uuidString.lowercased(),
            "lat": lat,
            "lng": lng,
            "recordedAt": df.string(from: now),
            "accuracyM": acc,
            "speedMps": speed,
            "heading": heading,
        ]
        if let c = cards.first(where: { $0.members.contains { $0.isOut } }) ?? cards.first(where: { $0.rep.isOut }) {
            if let p = primaryOf(c) { pt["orderNo"] = p.orderNo }
        }
        locBuffer.append(pt)
        let maxQ = max(50, rules.locationQueueMax)
        if locBuffer.count > maxQ { locBuffer.removeFirst(locBuffer.count - maxQ) }
        locationPointsQueued = locBuffer.count
        persistLocBuffer()
        if locBuffer.count >= 20 || now.timeIntervalSince(lastLocationFlush) > max(5, rules.uploadIntervalMs / 1000.0) {
            Task { await flushLocation(force: false) }
        }
    }

    /// 规则驱动的周期采样：即使静止，也每 uploadIntervalMs 上报一个当前点（P0-12）
    private func locationTick() {
        guard phase == .main, locationSharing, rules.locationEnabled, appActive else { return }
        let interval = max(3.0, rules.uploadIntervalMs / 1000.0)
        let now = Date()
        if now.timeIntervalSince(lastLocationSampleAt) >= interval {
            lastLocationSampleAt = now
            locator.requestOnce()
            if hasLocationFix {
                appendLocationPoint(lat: myLat, lng: myLng, acc: myAcc, speed: 0, heading: 0, dedupeMeters: 0)
            }
            Task { await flushLocation(force: false) }
        }
    }

    private func persistLocBuffer() {
        if !riderName.isEmpty {
            UserDefaults.standard.set(jsonString(locBuffer), forKey: locBufKey)
        }
    }

    func flushLocation(force: Bool) async {
        if flushingLocation || phase != .main { return }
        if locBuffer.isEmpty { return }
        if !locationSharing && !force { return }
        flushingLocation = true
        defer { flushingLocation = false }
        var batchCount = 0
        while !locBuffer.isEmpty && batchCount < 3 {
            let batch = Array(locBuffer.prefix(20))
            do {
                _ = try await client.postJson(
                    path: "location/track",
                    bodyJson: jsonString(["source": "gps", "points": batch])
                )
                locBuffer.removeFirst(batch.count)
                locationPointsQueued = locBuffer.count
                persistLocBuffer()
                lastLocationFlush = Date()
                batchCount += 1
                if batch.count < 20 { break }
            } catch {
                if handleCommon(error) { break }
                break
            }
        }
    }

    // MARK: - 路线规划 / 任务顺序（C2）

    func encodeQuery(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    func fetchTaskOrder(waveKey: String) async -> [String] {
        do {
            let text = try await client.getJson(path: "task-order", query: ["waveKey": waveKey])
            let d = parseJsonDict(text)
            return jStrings(d["orderKeys"])
        } catch {
            _ = handleCommon(error)
            return []
        }
    }

    func saveTaskOrder(waveKey: String, keys: [String]) async -> Bool {
        do {
            let path = "task-order?waveKey=" + encodeQuery(waveKey)
            _ = try await client.postJson(path: path, bodyJson: jsonString(["waveKey": waveKey, "orderKeys": keys]))
            await refreshBundle(silent: true)
            return true
        } catch {
            if handleCommon(error) { return false }
            banner = error.cMessage
            return false
        }
    }

    func saveTripSelection(waveKey: String, orderNos: [String]) async -> Bool {
        do {
            _ = try await client.postJson(path: "trip", bodyJson: jsonString(["waveKey": waveKey, "orderNos": orderNos]))
            await refreshBundle(silent: true)
            return true
        } catch {
            if handleCommon(error) { return false }
            return false
        }
    }

    /// 调服务端 route/plan；points 的 orderId 为数组下标字符串
    func requestRoutePlan(
        startLat: Double,
        startLng: Double,
        points: [GeoCoordPoint],
        preserveOrder: Bool,
        taskPreview: Bool
    ) async -> SRoutePlan? {
        if points.isEmpty { return SRoutePlan(orderNos: [], km: 0, minutes: 0, legs: [], longLeg: false, truncated: false, totalEligible: 0) }
        var pts: [[String: Any]] = []
        for (i, p) in points.enumerated() {
            pts.append(["orderId": String(i), "lat": p.lat, "lng": p.lng, "group": p.group.isEmpty ? "normal" : p.group])
        }
        var payload: [String: Any] = [
            "start": ["lat": startLat, "lng": startLng],
            "points": pts,
        ]
        if preserveOrder { payload["preserveOrder"] = true }
        if taskPreview { payload["taskPreview"] = true }
        do {
            let text = try await client.postJson(path: "route/plan", bodyJson: jsonString(payload))
            let res = parseJsonDict(text)
            guard res["orderIds"] != nil else { return nil }
            let ids = jArr(res["orderIds"]).map { jInt($0) }
            let legsRaw = jArr(res["legs"])
            guard ids.count <= points.count, ids.count == legsRaw.count else { return nil }
            guard ids.allSatisfy({ $0 >= 0 && $0 < points.count }), Set(ids).count == ids.count else { return nil }
            var legs: [SRouteLegInfo] = []
            var orderNos: [String] = []
            for (i, id) in ids.enumerated() {
                let p = points[id]
                let lg = jDict(legsRaw[i])
                orderNos.append(p.orderNo)
                legs.append(SRouteLegInfo(orderNo: p.orderNo, km: jDbl(lg["km"]), driveMin: jDbl(lg["driveMin"]), lat: p.lat, lng: p.lng, group: p.group))
            }
            return SRoutePlan(
                orderNos: orderNos,
                km: jDbl(res["km"]),
                minutes: jDbl(res["minutes"]),
                legs: legs,
                longLeg: jBool(res["longLeg"]),
                truncated: jBool(res["truncated"]),
                totalEligible: jInt(res["totalEligible"]) > 0 ? jInt(res["totalEligible"]) : points.count
            )
        } catch {
            if handleCommon(error) { return nil }
            banner = error.cMessage
            return nil
        }
    }

    // MARK: - 导航（2.3.0：完整导航引擎移至 NavEngine.swift，通过 model.nav 调用）

    // MARK: - 家庭地址（D3）

    func geoSearch(_ query: String) async -> [GeoPlace] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return [] }
        do {
            let text = try await client.postJson(path: "geo/search", bodyJson: jsonString(["query": q]))
            let d = parseJsonDict(text)
            let arr = jArr(d["results"]).isEmpty ? jArr(d["candidates"]) : jArr(d["results"])
            return arr.map { parseGeoPlace(jDict($0)) }
        } catch {
            if handleCommon(error) { return [] }
            banner = error.cMessage
            return []
        }
    }

    func geoResolve(_ placeId: String) async -> GeoPlace? {
        if placeId.isEmpty { return nil }
        do {
            let text = try await client.postJson(path: "geo/resolve", bodyJson: jsonString(["placeId": placeId]))
            return parseGeoPlace(parseJsonDict(text))
        } catch {
            if handleCommon(error) { return nil }
            banner = error.cMessage
            return nil
        }
    }

    func geoReverse(lat: Double, lng: Double) async -> GeoPlace? {
        do {
            let text = try await client.postJson(path: "geo/reverse", bodyJson: jsonString(["lat": lat, "lng": lng]))
            return parseGeoPlace(parseJsonDict(text))
        } catch {
            if handleCommon(error) { return nil }
            banner = error.cMessage
            return nil
        }
    }

    func saveHome(address: String, suburb: String, stateName: String, postcode: String, lat: Double, lng: Double, placeId: String) async -> (Bool, String) {
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return (false, tr("请填写家庭地址", "請填寫家庭地址", "Enter home address")) }
        let body: [String: Any] = [
            "address": a, "suburb": suburb, "state": stateName, "postcode": postcode,
            "lat": lat, "lng": lng, "placeId": placeId,
        ]
        do {
            _ = try await client.postJson(path: "home", bodyJson: jsonString(body))
            await refreshBundle(silent: true)
            return (true, tr("家庭地址已保存", "家庭地址已儲存", "Home address saved"))
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    func clearHome() async -> (Bool, String) {
        do {
            _ = try await client.deleteJson(path: "home")
            await refreshBundle(silent: true)
            return (true, tr("家庭地址已清除", "家庭地址已清除", "Home address cleared"))
        } catch {
            if handleCommon(error) { return (false, error.cMessage) }
            return (false, error.cMessage)
        }
    }

    // MARK: - WhatsApp 通知（D4）

    func loadWhatsAppStatus() async -> [String: Any] {
        do {
            let text = try await client.getJson(
                path: "whatsapp/status",
                query: [
                    "rider_name": riderName,
                    "owner_id": bundle?.ownerId ?? deviceToken,
                    "device_token": deviceToken,
                ]
            )
            let d = parseJsonDict(text)
            if let ch = d["channel"] as? [String: Any] { return ch }
            return d
        } catch {
            if handleCommon(error) { return [:] }
            return ["_error": error.cMessage]
        }
    }

    func bindWhatsApp(phone: String) async -> (Bool, [String: Any], String) {
        let ph = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        if ph.isEmpty { return (false, [:], tr("请填写手机号", "請填寫手機號碼", "Enter phone number")) }
        let body: [String: Any] = [
            "rider_name": riderName,
            "phone": ph,
            "owner_id": bundle?.ownerId ?? deviceToken,
            "device_token": deviceToken,
            "device_label": deviceName,
        ]
        do {
            let text = try await client.postJson(path: "whatsapp/bind", bodyJson: jsonString(body))
            return (true, parseJsonDict(text), "")
        } catch {
            if handleCommon(error) { return (false, [:], error.cMessage) }
            return (false, parseJsonDict(error.cRawBody), error.cMessage)
        }
    }

    // MARK: - 到货通话录音（D5）

    func loadArrivalRecordings() async -> [[String: Any]] {
        do {
            let text = try await client.getJson(path: "arrival-notice/list", query: [:])
            let d = parseJsonDict(text)
            return jArr(d["sessions"]).map { jDict($0) }.filter { jBool($0["hasRecording"]) }
        } catch {
            if handleCommon(error) { return [] }
            return []
        }
    }

    func loadArrivalRecordingBase64(id: String) async -> String? {
        if id.isEmpty { return nil }
        do {
            let b64 = try await client.getBase64(path: "arrival-notice/\(id)/recording", query: [:])
            return b64.isEmpty ? nil : b64
        } catch {
            if handleCommon(error) { return nil }
            return nil
        }
    }

    // MARK: - 通知 / 偏好（D2/D6/D7/D9）

    func requestNotifications() {
        NotificationManager.shared.requestPermission { [weak self] ok in
            self?.notificationsAuthorized = ok
        }
    }

    func testNotification() {
        NotificationManager.shared.notifyNewOrders(count: 0, body: tr("测试提醒：新订单响铃与振动", "測試提醒：新訂單響鈴與振動", "Test alert: new order ring and vibration"))
    }

    func setLanguage(_ id: String) {
        AppLang.set(id)
        language = id
    }

    func setTheme(_ key: String) {
        let k = AppThemes.normalize(key)
        UserDefaults.standard.set(k, forKey: "bris_theme")
        themeKey = k
    }

    // MARK: - 会话结束 / 退出（A11/A12）

    private func fixedSessionMessage(code: String, detail: String, retention: Int) -> String {
        let hours = retention > 0 ? retention : 12
        switch code {
        case "FIXED_ACCOUNT_DISABLED":
            return tr("固定账号已被停用，请联系管理员。", "固定帳號已被停用，請聯絡管理員。", "This fixed account is disabled. Contact the admin.")
        case "FIXED_ACCOUNT_NOT_FOUND", "FIXED_ACCOUNT_UNBOUND":
            return tr("固定账号不存在或未绑定脚夫，请联系管理员。", "固定帳號不存在或未綁定腳夫，請聯絡管理員。", "Fixed account not found or not bound to a courier. Contact the admin.")
        case "FIXED_ACCOUNT_EXPIRED":
            return tr("固定账号登录已过期，请重新登录。", "固定帳號登入已過期，請重新登入。", "Fixed account session expired. Please sign in again.")
        case "FIXED_SESSION_REPLACED":
            return tr("该固定账号已在其他设备登录，当前设备已退出。", "該固定帳號已在其他裝置登入，目前裝置已退出。", "This fixed account signed in on another device; you were signed out here.")
        case "FIXED_SESSION_EXPIRED":
            return tr("固定账号登录已超过 \(hours) 小时未活动，请重新登录。", "固定帳號登入已超過 \(hours) 小時未活動，請重新登入。", "Fixed account session expired after \(hours) hours of inactivity. Please sign in again.")
        case "FIXED_RETENTION_EXPIRED":
            return tr("固定账号登录已超过保留时长（\(hours) 小时），请重新登录。", "固定帳號登入已超過保留時長（\(hours) 小時），請重新登入。", "Fixed account session exceeded its \(hours)-hour retention. Please sign in again.")
        case "FIXED_LOGGED_OUT":
            return tr("已退出登录，请重新登录。", "已登出，請重新登入。", "Signed out. Please sign in again.")
        default:
            if !detail.isEmpty { return detail }
            if !code.isEmpty { return code }
            return tr("固定账号登录已失效，请重新登录。", "固定帳號登入已失效，請重新登入。", "Fixed account session ended. Please sign in again.")
        }
    }

    private func riderSessionMessage(code: String, detail: String) -> String {
        switch code {
        case "RIDER_SESSION_REPLACED":
            return tr("你的花名已在其他设备登录，当前设备已退出。如非本人操作，请重新选择花名核实。",
                      "你的花名已在其他裝置登入，目前裝置已退出。如非本人操作，請重新選擇花名核實。",
                      "Your name signed in on another device; this device was signed out. Verify again if this wasn't you.")
        case "RIDER_SESSION_EXPIRED":
            return tr("登录已过期，请重新选择花名。", "登入已過期，請重新選擇花名。", "Session expired. Please choose a name again.")
        case "RIDER_SESSION_ENDED":
            return tr("本次配送任务已全部完成，登录已自动注销。请重新点击花名并自拍核实。",
                      "本次配送任務已全部完成，登入已自動註銷。請重新點擊花名並自拍核實。",
                      "All deliveries are complete and you were signed out. Choose a name and take a selfie to verify again.")
        case "RIDER_VERIFY_EXPIRED":
            return tr("花名核实已过期，请重新选择花名。", "花名核實已過期，請重新選擇花名。", "Verification expired. Please choose a name again.")
        case "RIDER_LOGGED_OUT":
            return tr("已退出登录，请重新选择花名。", "已登出，請重新選擇花名。", "Signed out. Please choose a name again.")
        default:
            return detail.isEmpty ? tr("登录状态已失效，请重新登录。", "登入狀態已失效，請重新登入。", "Session ended. Please sign in again.") : detail
        }
    }

    private func sessionEndedMessage(code: String, detail: String) -> String {
        if code.hasPrefix("FIXED_") {
            return fixedSessionMessage(code: code, detail: detail, retention: bundle?.fixedRetentionHours ?? 0)
        }
        if code == "SUSPENDED" || code == "COURIER_SUSPENDED" {
            return detail.isEmpty ? tr("账号已被后台暂停接单，请联系配单员。", "帳號已被後台暫停接單，請聯絡配單員。", "Your account is suspended. Contact the dispatcher.") : detail
        }
        return riderSessionMessage(code: code, detail: detail)
    }

    private func handleSessionEnded(_ error: Error) {
        let isFixed = error.cServerCode.hasPrefix("FIXED_")
        let msg = sessionEndedMessage(code: error.cServerCode, detail: error.cMessage)
        let retention = bundle?.fixedRetentionHours ?? 0
        stopMainLoop()
        stopSlotsPolling()
        pendingTask?.cancel()
        pendingTask = nil
        locator.stop()
        locationSharing = false
        Task { await nav.exit() }
        nav.resetResumeFlag()
        bundle = nil
        busy = false
        client.logoutCookies()
        banner = msg
        phase = .login
        if isFixed {
            loginTab = .fixed
            account = rememberedAccount
        } else {
            loginTab = .flow
            Task {
                _ = try? await client.resetIdentity()
                await loadVerificationConfig()
                startSlotsPolling()
            }
        }
        _ = retention
    }

    /// 处理需要全局切换页面的错误。返回 true 表示已接管。
    @discardableResult
    func handleCommon(_ error: Error) -> Bool {
        let code = error.cCode
        if code == "URL_ACCESS" {
            startHandshake()
            return true
        }
        if code == "SESSION" || code == "SUSPENDED" || code == "COURIER_SUSPENDED" {
            handleSessionEnded(error)
            return true
        }
        return false
    }

    // MARK: - 退出登录 / 重置身份

    func logout() async {
        let wasFixed = bundle?.isFixed ?? false
        stopMainLoop()
        stopSlotsPolling()
        pendingTask?.cancel()
        pendingTask = nil
        locator.stop()
        locationSharing = false
        Task { await nav.exit() }
        nav.resetResumeFlag()
        _ = try? await client.logout()
        client.logoutCookies()
        bundle = nil
        rulesLoaded = false
        rules = SRules.fallback
        slots = []
        pendingStatus = ""
        pendingNote = ""
        pendingPhotoB64 = ""
        pendingRow = [:]
        riderName = ""
        password = ""
        fixedNotice = ""
        showTaskDonePrompt = false
        showDutyBlock = false
        dutyBlockers = []
        banner = tr("已退出登录", "已登出", "Signed out")
        phase = .login
        roleMessage = ""
        await loadVerificationConfig()
        if wasFixed {
            // P1-25 固定脚夫退出后回到固定账号页签并提示（与网页 ?out=1&fixed=1 一致）
            loginTab = .fixed
            fixedNotice = tr("已退出登录，请重新登录固定脚夫账号", "已登出，請重新登入固定腳夫帳號", "Signed out. Please sign in with your fixed courier account again.")
            account = rememberedAccount
        } else {
            loginTab = .flow
            startSlotsPolling()
        }
    }

    /// 我的页「重置身份」：停掉会话并通知服务端重置（设备标识保留，与网页一致）
    func resetIdentity() async {
        stopMainLoop()
        stopSlotsPolling()
        pendingTask?.cancel()
        pendingTask = nil
        locator.stop()
        locationSharing = false
        Task { await nav.exit() }
        nav.resetResumeFlag()
        _ = try? await client.resetIdentity()
        client.logoutCookies()
        bundle = nil
        slots = []
        pendingStatus = ""
        pendingNote = ""
        pendingPhotoB64 = ""
        pendingRow = [:]
        riderName = ""
        password = ""
        fixedNotice = ""
        showTaskDonePrompt = false
        showDutyBlock = false
        dutyBlockers = []
        banner = nil
        phase = .login
        loginTab = .flow
        roleMessage = tr("请重新选择身份，自拍核实通过后生效", "請重新選擇身分，自拍核實通過後生效", "Choose your identity again; it takes effect after selfie verification.")
        await loadVerificationConfig()
        startSlotsPolling()
    }

    func keepLoginAfterDone() {
        showTaskDonePrompt = false
        taskDonePromptShown = true
    }

    func logoutAfterDone() {
        showTaskDonePrompt = false
        Task { await logout() }
    }

    func dismissBanner() {
        banner = nil
    }

    /// 展示一条短暂的绿色成功提示
    func flash(_ text: String) {
        notice = text
        let t = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.notice == t { self?.notice = nil }
        }
    }

    func fail(_ text: String) {
        banner = text
    }
}
