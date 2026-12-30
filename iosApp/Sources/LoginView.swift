import SwiftUI
import Shared

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: Int = 0
    @State private var guestName: String = ""
    @State private var showSiteSelect = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("登录")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundColor(.white)
                        if let s = model.site {
                            Text("站点：\(s.label)")
                                .font(.system(size: 12))
                                .foregroundColor(.textSub)
                        }
                    }
                    Spacer()
                    Button(action: { showSiteSelect = true }) {
                        Text("切换站点")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.brandBlue)
                    }
                }
                .padding(.top, 18)

                if let b = model.banner {
                    BannerView(text: b)
                }

                Picker("", selection: $tab) {
                    Text("固定账号").tag(0)
                    Text("花名进入").tag(1)
                }
                .pickerStyle(SegmentedPickerStyle())

                if tab == 0 {
                    fixedAccountSection
                } else {
                    guestSection
                }

                if model.slotsLoading {
                    HStack(spacing: 8) {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .textSub))
                        Text("正在加载花名…").font(.system(size: 13)).foregroundColor(.textSub)
                    }
                }

                if !model.slots.isEmpty {
                    slotsSection
                }

                Spacer(minLength: 30)
            }
            .padding(.horizontal, 20)
        }
        .onAppear {
            if model.account.isEmpty {
                // 固定账号输入框预填上次登录账号（服务端 fixed/session 有返回时已在 model.account）
            }
        }
        .sheet(isPresented: $showSiteSelect) {
            VStack(spacing: 14) {
                Text("切换站点")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.top, 20)
                ForEach(model.sitesList, id: \.siteId) { s in
                    Button(action: {
                        showSiteSelect = false
                        model.chooseSite(s)
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.label).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                                Text(s.baseUrl).font(.system(size: 12)).foregroundColor(.textSub)
                            }
                            Spacer()
                            if model.site?.siteId == s.siteId {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.brandGreen)
                            }
                        }
                        .card()
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Spacer()
                Button(action: { showSiteSelect = false }) {
                    Text("取消")
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)
            .background(Color.brandBg.ignoresSafeArea())
        }
    }

    private var fixedAccountSection: some View {
        VStack(spacing: 12) {
            FieldBox(title: "账号", text: $model.account, keyboard: .emailAddress)
            FieldBox(title: "密码", text: $model.password, secure: true)
            Toggle(isOn: $model.remember) {
                Text("记住登录").font(.system(size: 14)).foregroundColor(.textSub)
            }
            .toggleStyle(SwitchToggleStyle(tint: .brandAccent))

            Button(action: {
                Task { await model.doFixedLogin() }
            }) {
                if model.busy {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text("登录并选择花名")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.busy)

            Text("登录固定账号后，从下方花名列表选择本次使用的花名。")
                .font(.system(size: 12))
                .foregroundColor(.textSub)
        }
        .padding(.top, 4)
    }

    private var guestSection: some View {
        VStack(spacing: 12) {
            FieldBox(title: "花名（输入你本次使用的花名）", text: $guestName)
            Text("无需账号密码。提交后等待管理员在后台批准，批准后自动进入。")
                .font(.system(size: 12))
                .foregroundColor(.textSub)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: {
                Task { await model.submitName(guestName) }
            }) {
                if model.busy {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text("提交花名，等待授权")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.busy)
        }
        .padding(.top, 4)
    }

    private var slotsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("选择花名")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Button(action: {
                    Task { await model.loadSlots() }
                }) {
                    Text("刷新")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.brandBlue)
                }
            }
            ForEach(model.slots, id: \.name) { slot in
                Button(action: {
                    if slot.isAvailable || slot.isMine {
                        Task { await model.submitName(slot.name) }
                    }
                }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(slot.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                            Text(slotSubtitle(slot))
                                .font(.system(size: 12))
                                .foregroundColor(.textSub)
                        }
                        Spacer()
                        Text(slotBadge(slot))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(slotColor(slot))
                    }
                    .card()
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(!slot.isAvailable && !slot.isMine)
            }
        }
    }

    private func slotSubtitle(_ slot: RiderSlot) -> String {
        if !slot.notice.isEmpty { return slot.notice }
        if slot.isMine { return "本机正在使用" }
        switch slot.state {
        case "occupied": return "被占用，剩余 \(slot.remainingSeconds / 60) 分钟"
        case "self": return "本机正在使用"
        default: return "可进入"
        }
    }

    private func slotBadge(_ slot: RiderSlot) -> String {
        if slot.isMine || slot.state == "self" { return "当前" }
        if slot.isAvailable { return "可用" }
        return "占用中"
    }

    private func slotColor(_ slot: RiderSlot) -> Color {
        if slot.isMine || slot.state == "self" { return .brandBlue }
        return slot.isAvailable ? .brandGreen : .textSub
    }
}