import SwiftUI
import Shared
import UIKit

private struct HandoverOption: Identifiable {
    let id: String
    let label: String
}

struct DeliverSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.presentationMode) var presentationMode
    let order: CourierOrder
    let onResult: (Bool, String) -> Void

    @State private var handover: String = "face"
    @State private var note: String = ""
    @State private var deliveryPhotos: [String] = []
    @State private var deliveryThumbs: [UIImage] = []
    @State private var cashPhotos: [String] = []
    @State private var cashThumbs: [UIImage] = []
    @State private var showPicker = false
    @State private var pickerSource: UIImagePickerController.SourceType = .camera
    @State private var pickerForCash = false
    @State private var showPhotoMenu = false
    @State private var menuForCash = false
    @State private var submitting = false
    @State private var errorText = ""

    private let handovers: [HandoverOption] = [
        HandoverOption(id: "face", label: "当面签收"),
        HandoverOption(id: "door", label: "放门口"),
        HandoverOption(id: "mailbox", label: "放信箱"),
        HandoverOption(id: "other", label: "其他"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("确认送达")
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

                Text(order.fullAddress)
                    .font(.system(size: 13))
                    .foregroundColor(.textSub)

                if order.isCash {
                    BannerView(text: "现金单：需拍摄现金收款凭证照片，金额 $\(String(format: "%.2f", order.total))", color: .brandAccent)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("交付方式")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.textSub)
                    Picker("", selection: $handover) {
                        ForEach(handovers) { item in
                            Text(item.label).tag(item.id)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                }

                photoSection(
                    title: order.isCash ? "送达照片（至少 1 张）" : "送达照片（至少 1 张）",
                    thumbs: deliveryThumbs,
                    onAdd: {
                        menuForCash = false
                        showPhotoMenu = true
                    },
                    onRemove: { index in
                        if index < deliveryThumbs.count {
                            deliveryThumbs.remove(at: index)
                            if index < deliveryPhotos.count { deliveryPhotos.remove(at: index) }
                        }
                    }
                )

                if order.isCash {
                    photoSection(
                        title: "现金收款凭证（至少 1 张）",
                        thumbs: cashThumbs,
                        onAdd: {
                            menuForCash = true
                            showPhotoMenu = true
                        },
                        onRemove: { index in
                            if index < cashThumbs.count {
                                cashThumbs.remove(at: index)
                                if index < cashPhotos.count { cashPhotos.remove(at: index) }
                            }
                        }
                    )
                }

                FieldBox(title: "备注（可选）", text: $note)

                if !errorText.isEmpty {
                    BannerView(text: errorText)
                }

                Button(action: { submit() }) {
                    if submitting {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("确认送达")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: .brandGreen))
                .disabled(submitting)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 18)
        }
        .background(Color.brandBg.ignoresSafeArea())
        .confirmationDialog("选择照片来源", isPresented: $showPhotoMenu, titleVisibility: .visible) {
            Button("拍照") {
                pickerSource = .camera
                pickerForCash = menuForCash
                showPicker = true
            }
            Button("从相册选择") {
                pickerSource = .photoLibrary
                pickerForCash = menuForCash
                showPicker = true
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showPicker) {
            ImagePicker(sourceType: pickerSource) { image in
                guard let url = ImageUtil.dataUrl(image) else {
                    errorText = "照片处理失败，请重试"
                    return
                }
                if pickerForCash {
                    cashPhotos.append(url)
                    cashThumbs.append(ImageUtil.thumbnail(image))
                } else {
                    deliveryPhotos.append(url)
                    deliveryThumbs.append(ImageUtil.thumbnail(image))
                }
            }
        }
    }

    private func photoSection(
        title: String,
        thumbs: [UIImage],
        onAdd: @escaping () -> Void,
        onRemove: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.textSub)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(0..<thumbs.count, id: \.self) { i in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: thumbs[i])
                                .resizable()
                                .scaledToFill()
                                .frame(width: 82, height: 82)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Button(action: { onRemove(i) }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(.brandRed)
                            }
                            .offset(x: 6, y: -6)
                        }
                    }
                    Button(action: onAdd) {
                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.brandAccent)
                            Text("添加")
                                .font(.system(size: 11))
                                .foregroundColor(.textSub)
                        }
                        .frame(width: 82, height: 82)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0B121B)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.cardLine, lineWidth: 1))
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func submit() {
        if submitting { return }
        if deliveryPhotos.isEmpty {
            errorText = "请至少拍摄 1 张送达照片"
            return
        }
        if order.isCash && cashPhotos.isEmpty {
            errorText = "现金单需拍摄 1 张现金收款凭证照片"
            return
        }
        errorText = ""
        submitting = true
        Task { @MainActor in
            let r = await model.deliver(
                order,
                handover: handover,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                deliveryPhotos: deliveryPhotos,
                cashPhotos: cashPhotos
            )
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