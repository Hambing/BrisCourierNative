import SwiftUI
import Shared

struct LoginView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let p = model.p
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let b = model.banner {
                    BannerView(text: b, color: p.red) { model.banner = nil }
                }
                tabBar
                if model.loginTab == .flow {
                    flowSection
                } else {
                    fixedSection
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .toastHost()
        .task {
            if model.loginTab == .flow && model.slots.isEmpty && !model.slotsLoading {
                await model.loadSlots()
            }
        }
    }

    private var header: some View {
        let p = model.p
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("BRIS " + tr("脚夫端", "腳夫端", "Courier"))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(p.text)
                if let site = model.site {
                    Text(site.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(p.accent)
                }
            }
            Spacer()
            // D10 登录页主题 / 语言快捷入口
            HStack(spacing: 8) {
                Button {
                    let all = AppThemes.all
                    let idx = all.firstIndex { $0.key == model.themeKey } ?? 0
                    let next = all[(idx + 1) % all.count]
                    model.setTheme(next.key)
                } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(p.text)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.card))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                }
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
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(p.text)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.card))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                }
            }
        }
        .padding(.top, 18)
    }

    private var tabBar: some View {
        let p = model.p
        return HStack(spacing: 8) {
            tabButton(title: tr("流动脚夫 · 选花名", "流動腳夫 · 選花名", "Ad-hoc · Pick a name"), active: model.loginTab == .flow) {
                model.switchLoginTab(.flow)
            }
            tabButton(title: tr("固定账号", "固定帳號", "Fixed account"), active: model.loginTab == .fixed) {
                model.switchLoginTab(.fixed)
            }
        }
    }

    private func tabButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        let p = model.p
        return Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: active ? .semibold : .regular))
                .foregroundColor(active ? .white : p.sub)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active ? p.accent : p.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(active ? Color.clear : p.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 流动脚夫：进入即展示花名卡片（A2/A3/A4/A9）

    private var flowSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 12) {
            if !model.cfgError.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("身份核验配置加载失败", "身分核驗設定載入失敗", "Failed to load verification settings"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.red)
                    Text(model.cfgError).font(.system(size: 12)).foregroundColor(p.sub)
                    Button {
                        Task { await model.retryLoadConfig() }
                    } label: {
                        Text(tr("重试", "重試", "Retry"))
                    }
                    .buttonStyle(SecondaryButtonStyle(bg: p.field, line: p.line, fg: p.text, small: true))
                    .frame(width: 100)
                }
                .card(p)
            }

            Text(model.roleNote)
                .font(.system(size: 13))
                .foregroundColor(p.sub)
                .lineSpacing(3)

            if !model.roleMessage.isEmpty {
                BannerView(text: model.roleMessage, color: p.accent)
            }

            if model.slotsLoading && model.slots.isEmpty {
                HStack { ProgressView().tint(p.accent); Text(tr("正在加载花名…", "正在載入花名…", "Loading names…")).foregroundColor(p.sub).font(.system(size: 13)) }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if model.slots.isEmpty {
                VStack(spacing: 10) {
                    Text(model.slotsError.isEmpty ? tr("当前没有可选花名", "目前沒有可選花名", "No names available") : model.slotsError)
                        .font(.system(size: 13))
                        .foregroundColor(p.sub)
                    Button {
                        Task { await model.loadSlots() }
                    } label: {
                        Text(tr("刷新花名", "重新整理花名", "Refresh"))
                    }
                    .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text, small: true))
                    .frame(width: 120)
                }
                .frame(maxWidth: .infinity)
                .card(p)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(model.slots, id: \.name) { slot in
                        slotCard(slot)
                    }
                }
                if model.roleBusy {
                    HStack(spacing: 8) {
                        ProgressView().tint(p.accent)
                        Text(tr("正在提交…", "正在提交…", "Submitting…")).font(.system(size: 13)).foregroundColor(p.sub)
                    }
                }
            }
        }
    }

    private func slotCard(_ slot: RiderSlot) -> some View {
        let p = model.p
        let mine = slot.isMine || slot.state == "self"
        let free = slot.isAvailable || mine
        let badgeText: String = mine
            ? tr("本机占用 · 点击继续", "本機佔用 · 點擊繼續", "This device · tap to continue")
            : (slot.isAvailable
                ? tr("可接单", "可接單", "Available")
                : (slot.occupiedBy == "active" ? tr("在线占用", "線上佔用", "In use") : tr("等待审核", "等待審核", "Pending")))
        let badgeColor: Color = mine ? p.accent : (slot.isAvailable ? p.green : (slot.occupiedBy == "active" ? p.red : p.blue))

        return Button {
            model.selectSlot(slot)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(slot.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(free ? p.text : p.sub)
                    Spacer()
                    Pill(text: badgeText, color: badgeColor)
                }
                if !slot.isAvailable && !mine {
                    if slot.remainingSeconds > 0 {
                        Text(tr("约剩 \(slot.remainingSeconds) 秒释放", "約剩 \(slot.remainingSeconds) 秒釋放", "About \(slot.remainingSeconds)s left"))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    if !slot.notice.isEmpty {
                        Text(slot.notice).font(.system(size: 12)).foregroundColor(p.sub)
                    }
                } else if !slot.notice.isEmpty {
                    Text(slot.notice).font(.system(size: 12)).foregroundColor(p.sub)
                }
            }
            .card(p)
            .opacity(free ? 1.0 : 0.65)
        }
        .buttonStyle(.plain)
        .disabled(model.roleBusy)
    }

    // MARK: - 固定账号（A1/A6/A7/A8）

    private var fixedSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 12) {
            if !model.fixedNotice.isEmpty {
                BannerView(text: model.fixedNotice, color: p.accent)
            }
            VStack(alignment: .leading, spacing: 12) {
                FieldBox(title: tr("固定账号（邮箱/账号）", "固定帳號（信箱/帳號）", "Fixed account (email/account)"), text: $model.account, keyboard: .emailAddress, placeholder: "name@example.com")
                FieldBox(title: tr("密码", "密碼", "Password"), text: $model.password, secure: true, placeholder: "••••••••")
                Button {
                    Task { await model.doFixedLogin() }
                } label: {
                    if model.busy {
                        ProgressView().tint(.white)
                    } else {
                        Text(tr("登录并直接进入", "登入並直接進入", "Sign in"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: p.accent, disabled: model.busy))
                .disabled(model.busy)

                Text(tr("固定账号登录成功后直接进入任务页，无需选择花名。忘记密码请联系管理员重置。",
                        "固定帳號登入成功後直接進入任務頁，無需選擇花名。忘記密碼請聯絡管理員重設。",
                        "A fixed account goes straight to Tasks after sign-in. Contact the admin to reset a forgotten password."))
                    .font(.system(size: 12))
                    .foregroundColor(p.sub)
                    .lineSpacing(2)
            }
            .card(p)
        }
    }
}
