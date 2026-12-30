import SwiftUI
import Shared
import UIKit

private enum ActiveSheet: Identifiable {
    case scan
    case deliver(CourierOrder)
    case undeliver(CourierOrder)

    var id: String {
        switch self {
        case .scan: return "scan"
        case .deliver(let o): return "deliver-" + o.orderNo
        case .undeliver(let o): return "undeliver-" + o.orderNo
        }
    }
}

struct TasksView: View {
    @EnvironmentObject var model: AppModel
    @State private var activeSheet: ActiveSheet? = nil
    @State private var toastText: String? = nil
    @State private var toastIsError: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.brandBg.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                if let b = model.banner {
                    BannerView(text: b)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                }
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if orders.isEmpty {
                            emptyView
                        } else {
                            ForEach(orders, id: \.orderNo) { order in
                                orderCard(order)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 120)
                }
            }
            scanButton
                .padding(.trailing, 20)
                .padding(.bottom, 28)
            if let t = toastText {
                toastView(t)
            }
        }
        .sheet(item: $activeSheet) { item in
            switch item {
            case .scan:
                ScanView()
                    .environmentObject(model)
            case .deliver(let order):
                DeliverSheet(order: order) { ok, msg in
                    showToast(msg, error: !ok)
                }
                .environmentObject(model)
            case .undeliver(let order):
                UndeliverSheet(order: order) { ok, msg in
                    showToast(msg, error: !ok)
                }
                .environmentObject(model)
            }
        }
        .onAppear {
            Task { @MainActor in
                await model.refreshBundle(silent: true)
            }
        }
    }

    private var orders: [CourierOrder] {
        model.bundle?.orders ?? []
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.riderName.isEmpty ? "脚夫" : model.riderName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                    Text(dutyLine)
                        .font(.system(size: 12))
                        .foregroundColor(model.dutyOn ? .brandGreen : .textSub)
                }
                Spacer()
                Button(action: {
                    Task { @MainActor in await model.toggleDuty() }
                }) {
                    Text(model.dutyOn ? "下线" : "上线")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(model.dutyOn ? .brandRed : .brandGreen)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(model.dutyOn ? Color.brandRed : Color.brandGreen, lineWidth: 1)
                        )
                }
                .disabled(model.busy)
                Button(action: {
                    Task { @MainActor in await model.refreshBundle() }
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(9)
                        .background(Circle().fill(Color.cardBg))
                }
                .disabled(model.busy)
            }
            HStack(spacing: 8) {
                statBox("全部", "\(orders.count)", .white)
                statBox("待取货", "\(orders.filter { !$0.pickedUp && !$0.finished }.count)", .brandAccent)
                statBox("配送中", "\(orders.filter { $0.outForDelivery }.count)", .brandBlue)
                statBox("已完成", "\(orders.filter { $0.finished }.count)", .brandGreen)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var dutyLine: String {
        if model.dutyOn { return "在线接单中" }
        return "当前离线（上线后才能取货/送达）"
    }

    private func statBox(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(.textSub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.cardBg))
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 40))
                .foregroundColor(.textSub)
            Text("暂无任务")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.textSub)
            Text("下拉点右上角刷新，或确认已上线并分配了包裹")
                .font(.system(size: 12))
                .foregroundColor(.textSub)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 80)
    }

    private var scanButton: some View {
        Button(action: { activeSheet = .scan }) {
            HStack(spacing: 6) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 20, weight: .bold))
                Text("扫码取货")
                    .font(.system(size: 15, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(
                Capsule().fill(Color.brandAccent)
                    .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)
            )
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "out_delivery": return .brandBlue
        case "delivered", "completed": return .brandGreen
        case "delivery_deferred": return .textSub
        default: return .brandAccent
        }
    }

    private func orderCard(_ order: CourierOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(order.orderNo)
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Spacer()
                Text(order.statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(statusColor(order.status))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(statusColor(order.status).opacity(0.16))
                    )
            }

            HStack(spacing: 6) {
                if order.isCash {
                    tag("现金单 $\(String(format: "%.2f", order.total))", .brandRed)
                }
                if order.isPriority {
                    tag("加急", .brandAccent)
                }
                if !order.timeSlot.isEmpty {
                    tag(order.timeSlot, .brandBlue)
                }
                if order.isDeferred {
                    tag("已暂缓", .textSub)
                }
                if order.isRedeliveryReady {
                    tag("可重派", .brandGreen)
                }
            }

            Text(order.customerName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)

            Text(order.fullAddress)
                .font(.system(size: 13))
                .foregroundColor(.textSub)
                .fixedSize(horizontal: false, vertical: true)

            if !order.phone.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.brandGreen)
                    Text(order.phone)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { call(order.phone) }) {
                        Text("拨号")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.brandGreen)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8).stroke(Color.brandGreen, lineWidth: 1))
                    }
                }
            }

            if !order.note.isEmpty {
                Text("备注：" + order.note)
                    .font(.system(size: 12))
                    .foregroundColor(.brandAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !order.deliveryMethod.isEmpty || !order.deliveryDate.isEmpty {
                Text([order.deliveryMethod, order.deliveryDate].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundColor(.textSub)
            }

            actionRow(order)
        }
        .card()
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.15)))
    }

    @ViewBuilder
    private func actionRow(_ order: CourierOrder) -> some View {
        if order.finished {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(.brandGreen)
                Text("已完成")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.brandGreen)
                Spacer()
            }
            .padding(.top, 2)
        } else if !order.pickedUp {
            HStack(spacing: 10) {
                Button(action: {
                    Task { @MainActor in
                        let r = await model.pickup(order)
                        showToast(r.1, error: !r.0)
                    }
                }) {
                    Text("取货")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.brandAccent))
                }
                .disabled(model.busy)
            }
            .padding(.top, 2)
        } else if order.outForDelivery {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: {
                        Task { @MainActor in
                            let r = await model.arrive(order)
                            showToast(r.1, error: !r.0)
                        }
                    }) {
                        Text("已到达")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.brandBlue, lineWidth: 1))
                    }
                    .disabled(model.busy)

                    Button(action: { activeSheet = .deliver(order) }) {
                        Text("送达")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.brandGreen))
                    }
                    .disabled(model.busy)
                }
                Button(action: { activeSheet = .undeliver(order) }) {
                    Text("未送达 / 暂缓")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.brandRed)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.brandRed.opacity(0.6), lineWidth: 1))
                }
                .disabled(model.busy)
            }
            .padding(.top, 2)
        } else {
            Text("已取货")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.textSub)
                .padding(.top, 2)
        }
    }

    private func call(_ phone: String) {
        let digits = phone.filter { "0123456789+".contains($0) }
        if digits.isEmpty { return }
        if let url = URL(string: "tel://\(digits)"), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    private func showToast(_ text: String, error: Bool) {
        if text.isEmpty { return }
        toastIsError = error
        toastText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastText == text { toastText = nil }
        }
    }

    private func toastView(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill((toastIsError ? Color.brandRed : Color.brandGreen).opacity(0.95))
            )
            .padding(.horizontal, 24)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}