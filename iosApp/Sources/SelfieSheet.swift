import SwiftUI
import UIKit

/// 前置相机拍照（A3 自拍核实）
struct FrontCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.presentationMode) var presentationMode

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.cameraDevice = .front
        c.cameraCaptureMode = .photo
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: FrontCameraPicker
        init(_ parent: FrontCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.presentationMode.wrappedValue.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}

struct SelfieSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let name: String

    @State private var image: UIImage? = nil
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var hint: String = ""

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Text(tr("自拍核实 · \(name)", "自拍核實 · \(name)", "Selfie verification · \(name)"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        model.cancelSelfie()
                        dismiss()
                    } label: {
                        Text(tr("取消", "取消", "Cancel"))
                            .font(.system(size: 14))
                            .foregroundColor(p.sub)
                    }
                }
                .padding(.top, 18)

                Text(tr("请正对镜头拍一张清晰的自拍照，提交后由配单员核实。", "請正對鏡頭拍一張清晰的自拍照，提交後由配單員核實。", "Take a clear selfie facing the camera. The dispatcher will review it."))
                    .font(.system(size: 13))
                    .foregroundColor(p.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(p.field)
                    if let img = image {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.badge.camera")
                                .font(.system(size: 54))
                                .foregroundColor(p.sub)
                            Text(tr("尚未拍照", "尚未拍照", "No photo yet"))
                                .font(.system(size: 13))
                                .foregroundColor(p.sub)
                        }
                    }
                }
                .frame(maxWidth: 320, maxHeight: 400)
                .clipped()

                if !hint.isEmpty {
                    Text(hint).font(.system(size: 12)).foregroundColor(p.red)
                }

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    if image == nil {
                        Button {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                showCamera = true
                            } else {
                                hint = tr("当前设备没有可用相机，请从相册选择自拍", "目前裝置沒有可用相機，請從相簿選擇自拍", "No camera available. Pick a selfie from library.")
                                showLibrary = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "camera.fill")
                                Text(tr("拍自拍照", "拍自拍照", "Take selfie"))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(color: p.accent))

                        Button {
                            showLibrary = true
                        } label: {
                            Text(tr("从相册选择", "從相簿選擇", "Choose from library"))
                        }
                        .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                    } else {
                        Button {
                            if let img = image {
                                model.confirmSelfie(img)
                                dismiss()
                            }
                        } label: {
                            Text(tr("确认提交", "確認提交", "Submit"))
                        }
                        .buttonStyle(PrimaryButtonStyle(color: p.green))

                        Button {
                            image = nil
                            hint = ""
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                showCamera = true
                            }
                        } label: {
                            Text(tr("重拍", "重拍", "Retake"))
                        }
                        .buttonStyle(SecondaryButtonStyle(bg: p.card, line: p.line, fg: p.text))
                    }
                }
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 18)
        }
        .sheet(isPresented: $showCamera) {
            FrontCameraPicker { img in
                image = img
                hint = ""
            }
        }
        .sheet(isPresented: $showLibrary) {
            ImagePicker(sourceType: .photoLibrary) { img in
                image = img
                hint = ""
            }
        }
    }
}
