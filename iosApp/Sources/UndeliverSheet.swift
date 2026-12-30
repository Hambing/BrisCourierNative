import SwiftUI
import Shared

private struct ReasonOption: Identifiable {
    let id: String
    let label: String
}

struct UndeliverSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.presentationMode) var presentationMode
    let order: CourierOrder
    let onResult: (Bool, String) -> Void

    @State private var reason: String = "customer_absent"
    @State private var note: String = ""
    @State private var submitting = false
    @State private var errorText = ""

    private let reasons: [ReasonOption] = [
        ReasonOption(id: "customer_absent", label: "无人应答"),
        ReasonOption(id: "phone_unreachable", label: "电话联系不上"),
        ReasonOption(id: "no_access", label: "无法进入"),
        ReasonOption(id: "reschedule", label: "客户改期"),
        ReasonOption(id: "other", label: "其他原因"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("未送达 / 暂缓")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                        Text(order.orderNo + " · " + order.customerName)
                            .font(.system(size: 12))
                            .foregroundColor(.textSub)
                    }
                    Spacer()
                    Button(action: { presentationMode.wrappedValue.dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.textSub)
                            .padding(9)
                            .background(Circle().fill(Color.cardBg))
                    }
                }
                .padding(.top, 18)

                VStack(spacing: 8) {
                    ForEach(reasons) { r in
                        Button(action: { reason = r.id }) {
                            HStack {
                                Text(r.label)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.white)
                                Spacer()
                                if reason == r.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.brandAccent)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(reason == r.id ? Color.brandAccent.opacity(0.16) : Color.cardBg)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(reason == r.id ? Color.brandAccent : Color.cardLine, lineWidth: 1)
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }

                FieldBox(title: "补充说明（可选）", text: $note)

                if !errorText.isEmpty {
                    BannerView(text: errorText)
                }

                Button(action: { submit() }) {
                    if submitting {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("提交未送达")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: .brandRed))
                .disabled(submitting)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 18)
        }
        .background(Color.brandBg.ignoresSafeArea())
    }

    private func submit() {
        if submitting { return }
        errorText = ""
        submitting = true
        Task { @MainActor in
            let r = await model.undeliver(order, reason: reason, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
            submitting = false
            if r.0 {
                onResult(true, r.1)
                presentationMode.wrappedValue.dismiss()
            } else {
                errorText = r.1
            }
        }
    }
}