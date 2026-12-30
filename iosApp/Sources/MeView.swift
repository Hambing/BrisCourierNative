import SwiftUI
import UIKit

struct MeView: View {
    @EnvironmentObject var model: AppModel
    @State private var showHome = false
    @State private var showWhatsApp = false
    @State private var showRecords = false
    @State private var showLogoutConfirm = false
    @State private var showResetConfirm = false

    var body: some View {
        let p = model.p
        VStack(spacing: 0) {
            HStack {
                Text(tr("我的", "我的", "Me"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(p.text)
                Spacer()
                Text(tr("版本 \(model.appVersion)", "版本 \(model.appVersion)", "v\(model.appVersion)"))
                    .font(.system(size: 11))
                    .foregroundColor(p.sub)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DutyCard()
                    infoCard
                    locationCard
                    notifyCard
                    homeCard
                    appearanceCard
                    identityCard
                    toolsCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
        }
        .toastHost()
        .sheet(isPresented: $showHome) { HomePickerView().environmentObject(model) }
        .sheet(isPresented: $showWhatsApp) { WhatsAppView().environmentObject(model) }
        .sheet(isPresented: $showRecords) { ArrivalRecListView().environmentObject(model) }
        .alert(tr("退出登录？", "登出？", "Sign out?"), isPresented: $showLogoutConfirm) {
            Button(tr("退出登录", "登出", "Sign out"), role: .destructive) {
                Task { await model.logout() }
            }
            Button(tr("取消", "取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("固定脚夫退出后回到固定账号登录页；流动脚夫回到花名选择页；定位共享会停止。", "固定腳夫登出後回到固定帳號登入頁；流動腳夫回到花名選擇頁；定位共享會停止。", "Fixed couriers return to the fixed account tab, ad-hoc couriers to name selection; location sharing stops."))
        }
        .alert(tr("重置身份？", "重設身分？", "Reset identity?"), isPresented: $showResetConfirm) {
            Button(tr("重置身份", "重設身分", "Reset"), role: .destructive) {
                Task { await model.resetIdentity() }
            }
            Button(tr("取消", "取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("将清除本机登录状态并回到花名页，需要重新自拍核实。", "將清除本機登入狀態並回到花名頁，需要重新自拍核實。", "Clears this device's session and returns to choose a name again with selfie verification."))
        }
    }

    // MARK: - 我的信息

    private var infoCard: some View {
        let p = model.p
        let b = model.bundle
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("我的信息", "我的資訊", "My info"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            infoRow(tr("代号", "代號", "Name"), model.riderName.isEmpty ? "—" : model.riderName)
            if !model.account.isEmpty {
                infoRow(tr("账号", "帳號", "Account"), model.account)
            }
            if b?.isFixed == true {
                infoRow(tr("类型", "類型", "Type"), tr("固定脚夫", "固定腳夫", "Fixed courier"))
            } else if model.account.isEmpty {
                infoRow(tr("账号", "帳號", "Account"), tr("流动脚夫", "流動腳夫", "Ad-hoc courier"))
            }
            infoRow(tr("已完成订单数", "已完成訂單數", "Completed orders"), "\(b?.allFinishedOrderCount ?? 0)")
            infoRow(tr("签收凭证数", "簽收憑證數", "Signed proofs"), "\(b?.allSignedPhotoCount ?? 0)")
            infoRow(tr("今日完成", "今日完成", "Completed today"), "\(b?.todayDeliveredCount ?? 0)")
            infoRow(tr("今日签收照片", "今日簽收照片", "Signed photos today"), "\(b?.todaySignedPhotoCount ?? 0)")
            infoRow(tr("待补照片包裹", "待補照片包裹", "Packages needing photos"), "\(b?.missingPhotoPackageCount ?? 0)")
            if model.proofQueueCount > 0 || model.undeliveredQueueCount > 0 {
                infoRow(tr("待同步队列", "待同步佇列", "Pending sync"), tr("凭证 \(model.proofQueueCount) · 暂缓 \(model.undeliveredQueueCount)", "憑證 \(model.proofQueueCount) · 暫緩 \(model.undeliveredQueueCount)", "Proof \(model.proofQueueCount) · Deferred \(model.undeliveredQueueCount)"))
            }
        }
        .card(p)
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        let p = model.p
        return HStack {
            Text(k).font(.system(size: 13)).foregroundColor(p.sub)
            Spacer()
            Text(v).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
        }
    }

    // MARK: - 位置共享（C4）

    private var locationCard: some View {
        let p = model.p
        let enabled = model.rules.locationEnabled
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("位置共享", "位置共享", "Location sharing"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                if !enabled {
                    Pill(text: tr("实时定位暂关闭", "即時定位暫關閉", "Location off"), color: p.red)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { enabled && model.locationSharing },
                    set: { model.setLocationSharing($0) }
                ))
                .labelsHidden()
                .tint(p.green)
                .disabled(!enabled)
            }
            if !enabled {
                Text(tr("服务端当前关闭了实时定位（location.enabled=false），暂时无法开启位置共享。",
                        "伺服器目前關閉了即時定位（location.enabled=false），暫時無法開啟位置共享。",
                        "Location sharing is disabled by server rules (location.enabled=false)."))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
            }
            Text(tr("开启后立即上报一次，并在应用切到后台时继续按定位变化上报（系统会请求“始终允许”定位权限）；关闭即停止。",
                    "開啟後立即上報一次，並在應用切到背景時繼續按定位變化上報（系統會請求「永遠允許」定位權限）；關閉即停止。",
                    "When on, location is reported now and continues in the background (iOS asks for Always permission). Turn off to stop."))
                .font(.system(size: 12))
                .foregroundColor(p.sub)
                .lineSpacing(2)
            HStack(spacing: 8) {
                Pill(text: model.hasLocationFix ? tr("已有定位", "已有定位", "GPS ready") : tr("等待定位", "等待定位", "Waiting for GPS"), color: model.hasLocationFix ? p.green : p.sub)
                if model.locationPointsQueued > 0 {
                    Pill(text: tr("待上报 \(model.locationPointsQueued) 点", "待上報 \(model.locationPointsQueued) 點", "\(model.locationPointsQueued) queued"), color: p.blue)
                }
                if model.locationAuthDenied {
                    Button {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    } label: {
                        Text(tr("去设置开启定位", "去設定開啟定位", "Open Settings"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.red)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(p)
    }

    // MARK: - 新订单提醒（D2）

    private var notifyCard: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("新订单提醒", "新訂單提醒", "New order alerts"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(p.text)
                Spacer()
                Pill(text: model.notificationsAuthorized ? tr("已授权", "已授權", "Allowed") : tr("未授权", "未授權", "Not allowed"), color: model.notificationsAuthorized ? p.green : p.red)
            }
            Text(tr("有新派单时发送系统通知，并响铃 + 振动。", "有新派單時發送系統通知，並響鈴 + 振動。", "Sends a system notification with ring and vibration for new orders."))
                .font(.system(size: 12))
                .foregroundColor(p.sub)
            HStack(spacing: 8) {
                if !model.notificationsAuthorized {
                    ActionBtn(title: tr("开启通知", "開啟通知", "Enable"), color: p.accent, filled: true) {
                        model.requestNotifications()
                    }
                    Button {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    } label: {
                        Text(tr("系统设置", "系統設定", "Settings"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(p.blue)
                    }
                    .buttonStyle(.plain)
                } else {
                    ActionBtn(title: tr("测试铃声", "測試鈴聲", "Test alert"), color: p.green, filled: true) {
                        model.testNotification()
                    }
                }
            }
        }
        .card(p)
    }

    // MARK: - 家庭地址（D3）

    private var homeCard: some View {
        let p = model.p
        let h = model.bundle?.home
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("家庭地址", "家庭地址", "Home address"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            if let h = h, !h.address.isEmpty {
                Text(h.address + ([h.suburb, h.stateName, h.postcode].filter { !$0.isEmpty }.isEmpty ? "" : ", " + [h.suburb, h.stateName, h.postcode].filter { !$0.isEmpty }.joined(separator: " ")))
                    .font(.system(size: 13))
                    .foregroundColor(p.text)
                HStack(spacing: 8) {
                    ActionBtn(title: tr("修改", "修改", "Edit"), color: p.blue) { showHome = true }
                    ActionBtn(title: tr("清除", "清除", "Clear"), color: p.red) {
                        Task {
                            let r = await model.clearHome()
                            if r.0 { model.flash(r.1) } else { model.fail(r.1) }
                        }
                    }
                }
            } else {
                Text(tr("用于路线结束时询问是否回家（暂未设置）。", "用於路線結束時詢問是否回家（尚未設定）。", "Used to ask whether to head home after a route (not set)."))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
                ActionBtn(title: tr("设置家庭地址", "設定家庭地址", "Set home"), color: p.accent, filled: true) { showHome = true }
            }
        }
        .card(p)
    }

    // MARK: - 界面样式 & 语言（D6/D7）

    private var appearanceCard: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 10) {
            Text(tr("界面样式", "介面樣式", "Appearance"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            HStack(spacing: 8) {
                ForEach(AppThemes.all, id: \.key) { t in
                    let active = model.themeKey == t.key
                    Button {
                        model.setTheme(t.key)
                    } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 3) {
                                Circle().fill(t.bg).frame(width: 14, height: 14)
                                Circle().fill(t.card).frame(width: 14, height: 14)
                                Circle().fill(t.accent).frame(width: 14, height: 14)
                            }
                            Text(t.name).font(.system(size: 12, weight: active ? .semibold : .regular)).foregroundColor(p.text)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? p.field : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(active ? p.accent : p.line, lineWidth: active ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(tr("语言", "語言", "Language"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
                .padding(.top, 4)
            HStack(spacing: 8) {
                ForEach(AppLang.options, id: \.id) { opt in
                    let active = model.language == opt.id
                    Button {
                        model.setLanguage(opt.id)
                    } label: {
                        Text(opt.label)
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? .white : p.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(active ? p.accent : p.field))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(p)
    }

    // MARK: - 身份核实 / 退出 / 切站

    private var identityCard: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 10) {
            Text(tr("身份与会话", "身分與工作階段", "Identity & session"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            ActionBtn(title: tr("重置身份（换花名需重新自拍核实）", "重設身分（換花名需重新自拍核實）", "Reset identity (verify again)"), color: p.accent) {
                showResetConfirm = true
            }
            ActionBtn(title: tr("退出登录", "登出", "Sign out"), color: p.red, filled: true) {
                showLogoutConfirm = true
            }
            ActionBtn(title: tr("切换站点", "切換站點", "Change site"), color: p.blue) {
                model.backToSites()
            }
        }
        .card(p)
    }

    // MARK: - 辅助工具：WhatsApp / 到货录音

    private var toolsCard: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 10) {
            Text(tr("通知与通话", "通知與通話", "Alerts & calls"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(p.text)
            ActionBtn(title: tr("WhatsApp 通知绑定", "WhatsApp 通知綁定", "WhatsApp alerts"), color: p.green) {
                showWhatsApp = true
            }
            ActionBtn(title: tr("到货通话录音", "到貨通話錄音", "Arrival call recordings"), color: p.blue) {
                showRecords = true
            }
        }
        .card(p)
    }
}
