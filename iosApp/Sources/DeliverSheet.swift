import SwiftUI

/// B7 整包送达 / B11 补传凭证（同一弹窗，按包裹状态自动切换模式）
struct DeliverSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let card: STaskCard
    var onDone: (() -> Void)? = nil

    @State private var handover: String = ""
    @State private var note: String = ""
    @State private var deliveryPhotos: [String] = []
    @State private var cashPhotos: [String] = []
    @State private var submitting = false
    @State private var errorMsg = ""
    @State private var ordersExpanded = false
    @State private var showUndeliver = false
    @State private var savingPhotos = false
    @State private var scrollTarget: String? = nil

    private var pkg: SPackage? { card.pkg }
    private var rep: SOrder { card.rep }
    private var isProofOnly: Bool { pkg?.isDeliveredAll ?? false }
    private var cashRequired: Bool { pkg?.cashRequired ?? false }
    private var cashTotal: Double { pkg?.cashTotal ?? 0 }

    private func friendlyError(_ msg: String) -> String {
        if msg.contains("登录已失效") || msg.contains("登录状态已失效") || msg.contains("重新登录") {
            return tr("登录状态已失效，请重新登录", "登入狀態已失效，請重新登入", "Session expired. Please sign in again.")
        }
        return msg
    }

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titleText)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(p.text)
                        Text(subTitle)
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

                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !errorMsg.isEmpty {
                            BannerView(text: errorMsg, color: p.red)
                        }
                        summaryCard
                        if !existingProofs.isEmpty {
                            existingProofsSection
                        }
                        if !isProofOnly {
                            handoverSection
                        }
                        PhotoAttachRow(
                            title: tr("交付照片", "交付照片", "Delivery photo"),
                            required: cashRequired,
                            photos: $deliveryPhotos
                        )
                        .card(p)
                        if cashRequired || !cashPhotos.isEmpty {
                            PhotoAttachRow(
                                title: tr("现金收款照片", "現金收款照片", "Cash photo"),
                                required: cashRequired,
                                photos: $cashPhotos
                            )
                            .card(p)
                        }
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

                        Text(isProofOnly
                             ? tr("补传凭证只补充照片，不会改变订单状态。", "補傳憑證只補充照片，不會改變訂單狀態。", "Adding proof only uploads photos and does not change order status.")
                             : tr("普通单交付照可稍后补传；现金单必须上传交付照与现金收款照。", "普通單交付照可稍後補傳；現金單必須上傳交付照與現金收款照。", "For normal orders the delivery photo can be added later; cash orders require both photos now."))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
                .onChange(of: scrollTarget) { t in
                    if let t = t { withAnimation { proxy.scrollTo(t, anchor: .center) } }
                }
                }

                VStack(spacing: 8) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if submitting {
                            ProgressView().tint(.white)
                        } else {
                            Text(primaryLabel)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(color: p.green, disabled: submitting))
                    .disabled(submitting)
                    if !isProofOnly {
                        HStack(spacing: 8) {
                            Button {
                                Task { await savePhotosOnly() }
                            } label: {
                                if savingPhotos {
                                    ProgressView().tint(p.blue)
                                } else {
                                    Text(tr("仅保存照片", "僅儲存照片", "Save photos only"))
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.blue))
                            .disabled(savingPhotos || submitting || (deliveryPhotos.isEmpty && cashPhotos.isEmpty))
                            .opacity((deliveryPhotos.isEmpty && cashPhotos.isEmpty) ? 0.5 : 1)

                            Button {
                                showUndeliver = true
                            } label: {
                                Text(tr("整包暂时无法交付（客人不在等）", "整包暫時無法交付（客人不在等）", "Cannot deliver now (customer absent)"))
                            }
                            .buttonStyle(SecondaryButtonStyle(bg: p.red.opacity(0.10), line: p.red.opacity(0.5), fg: p.red))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(p.bg)
            }
        }
        .sheet(isPresented: $showUndeliver) {
            UndeliverSheet(card: card).environmentObject(model)
        }
    }

    /// P2-28 动态主按钮文案
    private var primaryLabel: String {
        if isProofOnly { return tr("仅保存照片", "僅儲存照片", "Save photos only") }
        let n = card.members.count
        let cash = cashRequired || cashTotal > 0
        if n > 1 || cash {
            if n > 1 && cash {
                return tr("确认整包到货（\(n) 单）· 需收现金", "確認整包到貨（\(n) 單）· 需收現金", "Confirm whole package (\(n) orders) · Collect cash")
            }
            if n > 1 {
                return tr("确认整包到货（\(n) 单）", "確認整包到貨（\(n) 單）", "Confirm whole package (\(n) orders)")
            }
            return tr("确认到货 · 需收现金", "確認到貨 · 需收現金", "Confirm delivery · Collect cash")
        }
        return tr("确认整包到货（1 单）", "確認整包到貨（1 單）", "Confirm whole package (1 order)")
    }

    private func savePhotosOnly() async {
        if deliveryPhotos.isEmpty && cashPhotos.isEmpty {
            errorMsg = tr("请先拍摄照片", "請先拍攝照片", "Take a photo first")
            return
        }
        savingPhotos = true
        errorMsg = ""
        defer { savingPhotos = false }
        let r = await model.addProofs(card: card, deliveryPhotos: deliveryPhotos, cashPhotos: cashPhotos, handover: handover, note: note)
        if r.0 {
            model.flash(r.1)
            onDone?()
            dismiss()
        } else {
            errorMsg = friendlyError(r.1)
            Task { await model.refreshBundle(silent: true) }
        }
    }

    private var titleText: String {
        if isProofOnly { return tr("补传凭证", "補傳憑證", "Add proof") }
        if card.members.count > 1 { return tr("整包送达确认（合并 \(card.members.count) 单）", "整包送達確認（合併 \(card.members.count) 單）", "Deliver package (\(card.members.count) orders)") }
        return tr("确认送达", "確認送達", "Confirm delivery")
    }

    private var subTitle: String {
        if let pk = pkg, !pk.packageNo.isEmpty { return tr("包裹 \(pk.packageNo)", "包裹 \(pk.packageNo)", "Package \(pk.packageNo)") }
        return tr("订单 \(rep.orderNo)", "訂單 \(rep.orderNo)", "Order \(rep.orderNo)")
    }

    private var existingProofs: [SProofRow] {
        var out: [SProofRow] = []
        for m in card.members {
            out.append(contentsOf: model.bundle?.proofs(forOrderNo: m.orderNo) ?? [])
        }
        return out
    }

    private var summaryCard: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 8) {
            if let pk = pkg {
                HStack(spacing: 6) {
                    Text(tr("包裹 \(pk.packageNo)", "包裹 \(pk.packageNo)", "Package \(pk.packageNo)"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.text)
                    if pk.orderCount > 1 || card.members.count > 1 {
                        Pill(text: tr("合并 \(max(pk.orderCount, card.members.count)) 单", "合併 \(max(pk.orderCount, card.members.count)) 單", "\(max(pk.orderCount, card.members.count)) orders"), color: p.blue)
                    }
                    if pk.isDeferred {
                        Pill(text: tr("暂缓", "暫緩", "Deferred"), color: p.accent)
                    }
                }
            }
            if let pk = pkg, !pk.pendingOrderNos.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("待签收/待补订单（\(pk.pendingOrderNos.count) 单）", "待簽收/待補訂單（\(pk.pendingOrderNos.count) 單）", "Pending orders (\(pk.pendingOrderNos.count))"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(p.accent)
                    Text(pk.pendingOrderNos.joined(separator: "、"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(p.sub)
                }
            }
            if cashRequired || cashTotal > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "banknote.fill").foregroundColor(p.red)
                    Text(tr("本包现金合计 \(model.fmtMoney(cashTotal, rep.currency))（\(pkg?.cashOrderCount ?? 0) 单）", "本包現金合計 \(model.fmtMoney(cashTotal, rep.currency))（\(pkg?.cashOrderCount ?? 0) 單）", "Cash total \(model.fmtMoney(cashTotal, rep.currency)) (\(pkg?.cashOrderCount ?? 0) order(s))"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(p.red)
                }
            }
            if card.members.count > 1 {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { ordersExpanded.toggle() }
                } label: {                    HStack(spacing: 6) {
                        Image(systemName: ordersExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(p.blue)
                        Text(tr("包内订单（\(card.members.count) 单）", "包內訂單（\(card.members.count) 單）", "Orders in package (\(card.members.count))"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(p.blue)
                        Spacer()
                        Text(ordersExpanded ? tr("收起", "收起", "Collapse") : tr("展开", "展開", "Expand"))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.blue.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            if card.members.count <= 1 || ordersExpanded {
            ForEach(card.members, id: \.orderNo) { m in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.orderNo).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(p.sub)
                        Text(m.customerName).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                        Spacer()
                        Text(model.fmtMoney(m.total, m.currency)).font(.system(size: 13, weight: .semibold)).foregroundColor(m.isCash ? p.red : p.text)
                        if m.isCash { Pill(text: tr("现金", "現金", "Cash"), color: p.red) }
                    }
                    if !m.address.isEmpty {
                        Text(m.fullAddress).font(.system(size: 12)).foregroundColor(p.sub)
                    }
                    if !m.note.isEmpty {
                        Text(tr("客户备注：", "客戶備註：", "Customer note: ") + m.note).font(.system(size: 12)).foregroundColor(p.accent)
                    }
                }
                .padding(.vertical, 3)
                if m.orderNo != card.members.last?.orderNo {
                    Divider().background(p.line)
                }
            }
            }
        }
        .card(p)
    }

    private var existingProofsSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("已上传凭证（\(existingProofs.count)）", "已上傳憑證（\(existingProofs.count)）", "Uploaded proof (\(existingProofs.count))"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(p.text)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(existingProofs, id: \.id) { proof in
                        ProofThumbView(proof: proof)
                    }
                }
            }
        }
        .card(p)
    }

    private var handoverSection: some View {
        let p = model.p
        return VStack(alignment: .leading, spacing: 8) {
            if !errorMsg.isEmpty && handover.isEmpty {
                Text(errorMsg)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.red)
            }
            Text(tr("交付场景（必选）", "交付場景（必選）", "Handover (required)"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(p.text)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(handoverOptions(), id: \.code) { opt in
                    let active = handover == opt.code
                    Button {
                        handover = opt.code
                    } label: {
                        Text(opt.label)
                            .font(.system(size: 14, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? .white : p.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? p.accent : p.field))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(active ? Color.clear : p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(p)
        .id("handover")
    }

    private func submit() async {
        errorMsg = ""
        if !isProofOnly && handover.isEmpty {
            errorMsg = tr("请先选择交付场景", "請先選擇交付場景", "Choose a handover option")
            scrollTarget = "handover"
            return
        }
        if cashRequired && deliveryPhotos.isEmpty {
            errorMsg = tr("现金单必须上传交付照片", "現金單必須上傳交付照片", "Cash orders require a delivery photo")
            return
        }
        if cashRequired && cashPhotos.isEmpty {
            errorMsg = tr("现金单必须上传现金收款照片", "現金單必須上傳現金收款照片", "Cash orders require a cash photo")
            return
        }
        submitting = true
        defer { submitting = false }
        let result: (Bool, String)
        if isProofOnly {
            result = await model.addProofs(card: card, deliveryPhotos: deliveryPhotos, cashPhotos: cashPhotos, handover: handover, note: note)
        } else {
            result = await model.deliverCard(card: card, handover: handover, note: note, deliveryPhotos: deliveryPhotos, cashPhotos: cashPhotos)
        }
        if result.0 {
            model.flash(result.1)
            onDone?()
            dismiss()
        } else {
            errorMsg = friendlyError(result.1)
            Task { await model.refreshBundle(silent: true) }
        }
    }
}

/// B11 凭证查看 / 补传弹窗
struct ProofSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let card: STaskCard

    @State private var deliveryPhotos: [String] = []
    @State private var cashPhotos: [String] = []
    @State private var handover: String = ""
    @State private var note: String = ""
    @State private var submitting = false
    @State private var errorMsg = ""
    @State private var showDeliver = false

    private var proofs: [SProofRow] {
        var out: [SProofRow] = []
        for m in card.members {
            out.append(contentsOf: model.bundle?.proofs(forOrderNo: m.orderNo) ?? [])
        }
        return out
    }

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(tr("凭证与补传", "憑證與補傳", "Proof & upload"))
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
                    VStack(alignment: .leading, spacing: 14) {
                        if !errorMsg.isEmpty {
                            BannerView(text: errorMsg, color: p.red)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(packageTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(p.text)
                            let pk = card.pkg
                            if let pk = pk {
                                Text(tr("交付照 \(pk.deliveryPhotoCount) 张 · 现金照 \(pk.cashPhotoCount) 张 · 签收 \(pk.deliveryCount)/\(max(pk.orderCount, card.members.count)) 单",
                                        "交付照 \(pk.deliveryPhotoCount) 張 · 現金照 \(pk.cashPhotoCount) 張 · 簽收 \(pk.deliveryCount)/\(max(pk.orderCount, card.members.count)) 單",
                                        "Delivery photos \(pk.deliveryPhotoCount) · Cash photos \(pk.cashPhotoCount) · Delivered \(pk.deliveryCount)/\(max(pk.orderCount, card.members.count))"))
                                    .font(.system(size: 12))
                                    .foregroundColor(p.sub)
                                if pk.isNeedsFix {
                                    HStack(spacing: 6) {
                                        Pill(text: tr("待补照片", "待補照片", "Photo needed"), color: p.red)
                                        if pk.isMissingDelivery { Pill(text: tr("缺交付照", "缺交付照", "Missing delivery"), color: p.red) }
                                        if pk.isMissingCash { Pill(text: tr("缺现金照", "缺現金照", "Missing cash"), color: p.red) }
                                    }
                                }
                                if !pk.pendingOrderNos.isEmpty {
                                    Text(tr("待签收/待补订单：", "待簽收/待補訂單：", "Pending orders: ") + pk.pendingOrderNos.joined(separator: "、"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(p.accent)
                                }
                            }
                        }
                        .card(p)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("已上传凭证（\(proofs.count)）", "已上傳憑證（\(proofs.count)）", "Uploaded proof (\(proofs.count))"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.text)
                            if proofs.isEmpty {
                                Text(tr("暂无已上传凭证", "暫無已上傳憑證", "No proof uploaded yet"))
                                    .font(.system(size: 13))
                                    .foregroundColor(p.sub)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 10) {
                                        ForEach(proofs, id: \.id) { proof in
                                            ProofThumbView(proof: proof)
                                        }
                                    }
                                }
                            }
                        }
                        .card(p)

                        if !(card.pkg?.isDeliveredAll ?? false) {
                            PhotoAttachRow(title: tr("补传交付照片", "補傳交付照片", "Add delivery photo"), required: false, photos: $deliveryPhotos).card(p)
                            PhotoAttachRow(title: tr("补传现金照片", "補傳現金照片", "Add cash photo"), required: false, photos: $cashPhotos).card(p)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tr("交付场景（可选）", "交付場景（可選）", "Handover (optional)")).font(.system(size: 12, weight: .medium)).foregroundColor(p.sub)
                                HStack(spacing: 6) {
                                    ForEach(handoverOptions(), id: \.code) { opt in
                                        let active = handover == opt.code
                                        Button {
                                            handover = active ? "" : opt.code
                                        } label: {
                                            Text(opt.label)
                                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                                .foregroundColor(active ? .white : p.text)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 7)
                                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(active ? p.accent : p.field))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .card(p)
                            Button {
                                Task {
                                    submitting = true
                                    errorMsg = ""
                                    let r = await model.addProofs(card: card, deliveryPhotos: deliveryPhotos, cashPhotos: cashPhotos, handover: handover, note: note)
                                    submitting = false
                                    if r.0 {
                                        model.flash(r.1)
                                        deliveryPhotos = []
                                        cashPhotos = []
                                        await model.refreshBundle(silent: true)
                                        dismiss()
                                    } else {
                                        let msg = r.1
                                        errorMsg = (msg.contains("登录已失效") || msg.contains("登录状态已失效")) ? tr("登录状态已失效，请重新登录", "登入狀態已失效，請重新登入", "Session expired. Please sign in again.") : msg
                                        await model.refreshBundle(silent: true)
                                    }
                                }
                            } label: {
                                if submitting {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(tr("仅保存照片", "僅儲存照片", "Save photos only"))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(color: p.accent, disabled: submitting || (deliveryPhotos.isEmpty && cashPhotos.isEmpty)))
                            .disabled(submitting || (deliveryPhotos.isEmpty && cashPhotos.isEmpty))
                        } else {
                            Button {
                                showDeliver = true
                            } label: {
                                Text(tr("打开送达确认", "開啟送達確認", "Open delivery confirm"))
                            }
                            .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
        }
        .sheet(isPresented: $showDeliver) {
            DeliverSheet(card: card).environmentObject(model)
        }
    }

    private var packageTitle: String {
        if let pk = card.pkg, !pk.packageNo.isEmpty {
            return tr("包裹 \(pk.packageNo)（\(card.members.count) 单）", "包裹 \(pk.packageNo)（\(card.members.count) 單）", "Package \(pk.packageNo) (\(card.members.count) orders)")
        }
        return tr("订单 \(card.rep.orderNo)", "訂單 \(card.rep.orderNo)", "Order \(card.rep.orderNo)")
    }
}
