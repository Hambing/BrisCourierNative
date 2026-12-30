import SwiftUI
import UIKit

// MARK: - 文案与选项

func handoverOptions() -> [(code: String, label: String)] {
    [
        ("face", tr("面对面交付", "面對面交付", "Handed to customer")),
        ("door", tr("放门口", "放門口", "Left at door")),
        ("mailbox", tr("放邮箱", "放信箱", "In mailbox")),
        ("other", tr("其他位置", "其他位置", "Other place")),
    ]
}

func handoverLabel(_ code: String) -> String {
    handoverOptions().first { $0.code == code }?.label ?? code
}

func undeliverReasons() -> [(code: String, label: String)] {
    [
        ("customer_absent", tr("客人不在/无人应答", "客人不在/無人應答", "Customer not home / no answer")),
        ("phone_unreachable", tr("电话无人接", "電話無人接", "Phone not answered")),
        ("no_access", tr("地址无法进入", "地址無法進入", "Cannot access address")),
        ("reschedule", tr("客人要求改时间", "客人要求改時間", "Customer asked to reschedule")),
        ("other", tr("其他", "其他", "Other")),
    ]
}

func undeliverReasonLabel(_ code: String) -> String {
    undeliverReasons().first { $0.code == code }?.label ?? code
}

func proofKindLabel(_ kind: String) -> String {
    switch kind {
    case "delivery": return tr("交付照", "交付照", "Delivery")
    case "cash": return tr("现金照", "現金照", "Cash")
    case "attempt": return tr("现场照", "現場照", "Scene")
    default: return kind
    }
}

func openAppleMaps(lat: Double, lng: Double, address: String) {
    var url: URL?
    if lat != 0 || lng != 0 {
        url = URL(string: "http://maps.apple.com/?daddr=\(lat),\(lng)&dirflg=d")
    } else if !address.isEmpty, let e = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
        url = URL(string: "http://maps.apple.com/?daddr=\(e)&dirflg=d")
    }
    if let u = url { UIApplication.shared.open(u) }
}

func openGoogleMaps(lat: Double, lng: Double, address: String) {
    var url: URL?
    if lat != 0 || lng != 0 {
        url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)&travelmode=driving")
    } else if !address.isEmpty, let e = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
        url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(e)&travelmode=driving")
    }
    if let u = url { UIApplication.shared.open(u) }
}

// MARK: - 上线 / 下线卡片（B4）

struct DutyCard: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let p = model.p
        let d = model.duty
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(d.isSuspended ? p.red : (d.isOnline ? p.green : p.sub))
                        .frame(width: 9, height: 9)
                    Text(d.isSuspended ? tr("已暂停", "已暫停", "Suspended") : (d.isOnline ? tr("已上线", "已上線", "Online") : tr("已下线", "已下線", "Offline")))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(p.text)
                }
                if !d.note.isEmpty {
                    Text(d.note).font(.system(size: 12)).foregroundColor(p.sub)
                } else {
                    Text(d.isOnline ? tr("正在接收新派单", "正在接收新派單", "Receiving new orders") : tr("下线后不接收新派单，登录状态仍保留", "下線後不接收新派單，登入狀態仍保留", "No new orders while offline; you stay signed in"))
                        .font(.system(size: 12)).foregroundColor(p.sub)
                }
            }
            Spacer()
            Button {
                Task { await model.toggleDuty() }
            } label: {
                if model.dutyBusy {
                    ProgressView().tint(.white)
                } else {
                    Text(d.isOnline ? tr("下线", "下線", "Go offline") : tr("上线", "上線", "Go online"))
                }
            }
            .buttonStyle(PrimaryButtonStyle(color: d.isOnline ? p.blue : p.green, disabled: d.isSuspended || model.dutyBusy))
            .frame(width: 108)
            .disabled(d.isSuspended || model.dutyBusy)
        }
        .card(p)
    }
}

// MARK: - 照片附件

struct PhotoAttachRow: View {
    @EnvironmentObject var model: AppModel
    let title: String
    var required: Bool = false
    @Binding var photos: [String]
    @State private var showCamera = false
    @State private var showLibrary = false

    var body: some View {
        let p = model.p
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(p.text)
                if required {
                    Text(tr("*必传", "*必傳", "*Required")).font(.system(size: 11)).foregroundColor(p.red)
                }
                Spacer()
                Text("\(photos.count)").font(.system(size: 12)).foregroundColor(p.sub)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(photos.enumerated()), id: \.offset) { idx, item in
                        ZStack(alignment: .topTrailing) {
                            if let img = b64Image(item) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 76, height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.field).frame(width: 76, height: 76)
                            }
                            Button {
                                if idx < photos.count { photos.remove(at: idx) }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(.white)
                                    .background(Circle().fill(Color.black.opacity(0.55)))
                            }
                            .padding(2)
                        }
                    }
                    Button {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) { showCamera = true } else { showLibrary = true }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                            Text(tr("拍照", "拍照", "Camera")).font(.system(size: 11))
                        }
                        .foregroundColor(p.sub)
                        .frame(width: 76, height: 76)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.field))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Button {
                        showLibrary = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.on.rectangle")
                            Text(tr("相册", "相簿", "Library")).font(.system(size: 11))
                        }
                        .foregroundColor(p.sub)
                        .frame(width: 76, height: 76)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.field))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(p.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            ImagePicker(sourceType: .camera) { img in
                if let d = ImageUtil.dataUrl(img, maxSide: 1200, quality: 0.68) { photos.append(d) }
            }
        }
        .sheet(isPresented: $showLibrary) {
            ImagePicker(sourceType: .photoLibrary) { img in
                if let d = ImageUtil.dataUrl(img, maxSide: 1200, quality: 0.68) { photos.append(d) }
            }
        }
    }
}

/// 已上传凭证缩略图（B11 查看 proof-image）
struct ProofThumbView: View {
    @EnvironmentObject var model: AppModel
    let proof: SProofRow
    @State private var b64: String? = nil
    @State private var failed = false

    var body: some View {
        let p = model.p
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                if let s = b64, let img = b64Image(s) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo").foregroundColor(p.sub)
                } else {
                    ProgressView().tint(p.sub)
                }
            }
            .frame(width: 92, height: 92)
            .background(p.field)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(proofKindLabel(proof.kind)).font(.system(size: 11, weight: .medium)).foregroundColor(p.text)
            if !proof.note.isEmpty {
                Text(proof.note).font(.system(size: 10)).foregroundColor(p.sub).lineLimit(2)
            }
            if !proof.createdAt.isEmpty {
                Text(shortTime(proof.createdAt)).font(.system(size: 10)).foregroundColor(p.sub)
            }
        }
        .frame(width: 96, alignment: .leading)
        .task(id: proof.id) {
            if b64 == nil && !failed {
                let s = await model.loadProofImageBase64(id: proof.id)
                if let s = s, !s.isEmpty {
                    b64 = s
                } else {
                    failed = true
                }
            }
        }
    }
}

/// 小标签
struct Pill: View {
    let text: String
    var color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.16)))
    }
}
