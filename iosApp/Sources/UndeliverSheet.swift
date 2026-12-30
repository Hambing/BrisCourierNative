import SwiftUI

/// B8 未送达（整包暂缓）弹窗
struct UndeliverSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let card: STaskCard
    var onDone: (() -> Void)? = nil

    @State private var reason: String = ""
    @State private var note: String = ""
    @State private var photo: String = ""
    @State private var submitting = false
    @State private var errorMsg = ""

    private var members: [SOrder] { card.members }
    private var packageTitle: String {
        if let pk = card.pkg, !pk.packageNo.isEmpty {
            return tr("包裹 \(pk.packageNo)", "包裹 \(pk.packageNo)", "Package \(pk.packageNo)")
        }
        return tr("订单 \(card.rep.orderNo)", "訂單 \(card.rep.orderNo)", "Order \(card.rep.orderNo)")
    }

    var body: some View {
        let p = model.p
        let reasons = undeliverReasons()
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("未送达（整包暂缓）", "未送達（整包暫緩）", "Undelivered (whole package)"))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(p.text)
                        Text(packageTitle + (members.count > 1 ? tr(" · 合并 \(members.count) 单将一起暂缓", " · 合併 \(members.count) 單將一起暫緩", " · \(members.count) orders deferred together") : ""))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("取消", "取消", "Cancel")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !errorMsg.isEmpty {
                            BannerView(text: errorMsg, color: p.red)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(members, id: \.orderNo) { m in
                                HStack {
                                    Text(m.orderNo).font(.system(size: 12, design: .monospaced)).foregroundColor(p.sub)
                                    Text(m.customerName).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                    Spacer()
                                    if m.isCash {
                                        Pill(text: tr("现金 \(model.fmtMoney(m.cashAmount > 0 ? m.cashAmount : m.total, m.currency))", "現金 \(model.fmtMoney(m.cashAmount > 0 ? m.cashAmount : m.total, m.currency))", "Cash \(model.fmtMoney(m.cashAmount > 0 ? m.cashAmount : m.total, m.currency))"), color: p.red)
                                    }
                                }
                                if !m.fullAddress.isEmpty {
                                    Text(m.fullAddress).font(.system(size: 12)).foregroundColor(p.sub)
                                }
                            }
                        }
                        .card(p)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("未送达原因（必选）", "未送達原因（必選）", "Reason (required)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.text)
                            ForEach(reasons, id: \.code) { r in
                                let active = reason == r.code
                                Button {
                                    reason = r.code
                                } label: {
                                    HStack {
                                        Image(systemName: active ? "largecircle.fill.circle" : "circle")
                                            .foregroundColor(active ? p.accent : p.sub)
                                        Text(r.label)
                                            .font(.system(size: 14, weight: active ? .semibold : .regular))
                                            .foregroundColor(p.text)
                                        Spacer()
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 10)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(active ? p.accent.opacity(0.14) : p.field))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .card(p)

                        PhotoAttachRow(title: tr("现场照片（可选）", "現場照片（可選）", "Scene photo (optional)"), required: false, photos: Binding(
                            get: { photo.isEmpty ? [] : [photo] },
                            set: { photo = $0.first ?? "" }
                        ))
                        .card(p)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("备注（可选）", "備註（可選）", "Note (optional)"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(p.sub)
                            TextEditor(text: $note)
                                .font(.system(size: 14))
                                .foregroundColor(p.text)
                                .frame(height: 70)
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.field))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
                        }
                        .card(p)

                        Text(tr("提交时会附带当前定位（若已授权定位）。暂缓后订单进入「暂缓待处理」，可再次配送。",
                                "提交時會附帶目前定位（若已授權定位）。暫緩後訂單進入「暫緩待處理」，可再次配送。",
                                "Current location is attached if permitted. Deferred orders move to the deferred list and can be retried."))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }

                VStack(spacing: 8) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if submitting {
                            ProgressView().tint(.white)
                        } else {
                            Text(tr("确认暂缓", "確認暫緩", "Confirm undelivered"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(color: p.accent, disabled: submitting || reason.isEmpty))
                    .disabled(submitting || reason.isEmpty)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
    }

    private func submit() async {
        if reason.isEmpty {
            errorMsg = tr("请选择未送达原因", "請選擇未送達原因", "Choose a reason")
            return
        }
        errorMsg = ""
        submitting = true
        defer { submitting = false }
        let r = await model.undeliverCard(card: card, reason: reason, note: note, photoDataUrl: photo)
        if r.0 {
            model.flash(r.1)
            onDone?()
            dismiss()
        } else {
            errorMsg = r.1
        }
    }
}
