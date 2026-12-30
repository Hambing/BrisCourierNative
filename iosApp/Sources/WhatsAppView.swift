import SwiftUI
import UIKit

/// D4 WhatsApp 通知绑定
struct WhatsAppView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var status: [String: Any] = [:]
    @State private var phone: String = ""
    @State private var bindData: [String: Any] = [:]
    @State private var loading = false
    @State private var busy = false
    @State private var errorMsg = ""
    @State private var hint = ""

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(tr("WhatsApp 通知", "WhatsApp 通知", "WhatsApp alerts"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("关闭", "關閉", "Close")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !errorMsg.isEmpty { BannerView(text: errorMsg, color: p.red) }
                        if !hint.isEmpty { Text(hint).font(.system(size: 12)).foregroundColor(p.accent) }

                        // 当前状态
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(tr("当前绑定状态", "目前綁定狀態", "Current status"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.text)
                                Spacer()
                                Button {
                                    Task { await loadStatus() }
                                } label: {
                                    Text(loading ? tr("加载中…", "載入中…", "Loading…") : tr("刷新", "重新整理", "Refresh"))
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(p.blue)
                                }
                                .buttonStyle(.plain)
                                .disabled(loading)
                            }
                            let err = jStr(status["_error"])
                            if !err.isEmpty {
                                Text(err).font(.system(size: 13)).foregroundColor(p.red)
                            } else if status.isEmpty {
                                Text(tr("暂无数据", "暫無資料", "No data")).font(.system(size: 13)).foregroundColor(p.sub)
                            } else {
                                let st = jStr(status["status"])
                                HStack(spacing: 8) {
                                    Pill(text: st.isEmpty ? "—" : st, color: st.lowercased().contains("bind") || st.lowercased().contains("connect") ? p.green : p.accent)
                                    let ph = jStr(status["phone"]).isEmpty ? jStr(status["wa_phone"]) : jStr(status["phone"])
                                    if !ph.isEmpty {
                                        Text(ph).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                    }
                                }
                                let extra = jStr(status["detail"]).isEmpty ? jStr(status["message"]) : jStr(status["detail"])
                                if !extra.isEmpty {
                                    Text(extra).font(.system(size: 12)).foregroundColor(p.sub)
                                }
                            }
                        }
                        .card(p)

                        // 绑定
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("绑定手机号", "綁定手機號碼", "Bind phone number"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(p.text)
                            FieldBox(title: tr("WhatsApp 手机号（含国家区号）", "WhatsApp 手機號碼（含國碼）", "WhatsApp phone (with country code)"), text: $phone, keyboard: .phonePad, placeholder: "+61 4xx xxx xxx")
                            Button {
                                Task { await bind() }
                            } label: {
                                if busy {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(tr("生成绑定码", "產生綁定碼", "Generate bind code"))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(color: p.green, disabled: busy || phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                            .disabled(busy || phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Text(tr("生成后在 WhatsApp 中打开绑定链接，向指定号码发送绑定码即可完成绑定。",
                                    "產生後在 WhatsApp 中開啟綁定連結，向指定號碼發送綁定碼即可完成綁定。",
                                    "Open the link in WhatsApp and send the code to the business number to finish binding."))
                                .font(.system(size: 12))
                                .foregroundColor(p.sub)
                        }
                        .card(p)

                        // 绑定结果
                        if !bindData.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tr("绑定信息", "綁定資訊", "Bind details"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.text)
                                let code = jStr(bindData["code"])
                                let biz = jStr(bindData["business_number"])
                                let exp = jStr(bindData["expires_at"])
                                let wa = jStr(bindData["wa_url"])
                                if !code.isEmpty {
                                    HStack {
                                        Text(code)
                                            .font(.system(size: 24, weight: .heavy, design: .monospaced))
                                            .foregroundColor(p.accent)
                                        Spacer()
                                        Button {
                                            UIPasteboard.general.string = code
                                            model.flash(tr("已复制绑定码", "已複製綁定碼", "Code copied"))
                                        } label: {
                                            Text(tr("复制", "複製", "Copy"))
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundColor(p.blue)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                if !biz.isEmpty {
                                    HStack {
                                        Text(tr("业务号码", "業務號碼", "Business number")).font(.system(size: 12)).foregroundColor(p.sub)
                                        Spacer()
                                        Text(biz).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                    }
                                }
                                if !exp.isEmpty {
                                    Text(tr("有效期至 ", "有效期至 ", "Valid until ") + shortTime(exp))
                                        .font(.system(size: 12))
                                        .foregroundColor(p.sub)
                                }
                                if !wa.isEmpty {
                                    Button {
                                        if let u = URL(string: wa) { UIApplication.shared.open(u) }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "message.fill")
                                            Text(tr("在 WhatsApp 中打开", "在 WhatsApp 中開啟", "Open in WhatsApp"))
                                        }
                                    }
                                    .buttonStyle(PrimaryButtonStyle(color: p.green))
                                }
                            }
                            .card(p)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
        }
        .onAppear {
            Task { await loadStatus() }
        }
    }

    private func loadStatus() async {
        loading = true
        defer { loading = false }
        let s = await model.loadWhatsAppStatus()
        if jStr(s["_error"]).isEmpty {
            errorMsg = ""
        }
        status = s
    }

    private func bind() async {
        errorMsg = ""
        hint = ""
        busy = true
        defer { busy = false }
        let r = await model.bindWhatsApp(phone: phone)
        if r.0 {
            bindData = r.1
            hint = tr("绑定码已生成，请在有效期内完成发送。", "綁定碼已產生，請在有效期內完成發送。", "Bind code generated. Send it before it expires.")
            await loadStatus()
        } else {
            bindData = r.1
            errorMsg = r.2
        }
    }
}
