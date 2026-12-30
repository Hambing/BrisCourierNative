import SwiftUI
import UIKit

extension Color {
    init(hex: UInt) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Color(hex: 0xFF8A3D)
    var disabled: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(disabled ? 0.4 : (configuration.isPressed ? 0.72 : 1.0)))
            )
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var bg: Color = Color(hex: 0x1A2432)
    var line: Color = Color(hex: 0x2A3A4D)
    var fg: Color = .white
    var small: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 13 : 15, weight: .medium))
            .foregroundColor(fg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, small ? 8 : 12)
            .padding(.horizontal, small ? 10 : 0)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(line, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1.0)
    }
}

/// 通用圆角卡片背景（随主题）
struct CardBackground: ViewModifier {
    let p: AppPalette
    var padded: Bool = true
    func body(content: Content) -> some View {
        content
            .padding(padded ? 14 : 0)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(p.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(p.line, lineWidth: 1)
            )
    }
}

extension View {
    func card(_ p: AppPalette, padded: Bool = true) -> some View {
        modifier(CardBackground(p: p, padded: padded))
    }
}

struct BannerView: View {
    let text: String
    var color: Color = Color(hex: 0xE5534B)
    var onTap: (() -> Void)? = nil
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.9)))
            .onTapGesture { onTap?() }
    }
}

struct FieldBox: View {
    @EnvironmentObject var model: AppModel
    let title: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var placeholder: String = ""
    var body: some View {
        let p = model.p
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(p.sub)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            .font(.system(size: 16))
            .foregroundColor(p.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.field))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.line, lineWidth: 1))
        }
    }
}

/// 通用顶部提示宿主：展示 model.notice（绿）/ model.banner（红）
struct ToastHost: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            VStack(spacing: 6) {
                if let n = model.notice {
                    BannerView(text: n, color: model.p.green)
                }
                if let b = model.banner {
                    BannerView(text: b, color: model.p.red) { model.banner = nil }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .animation(.easeInOut(duration: 0.2), value: model.notice)
            .animation(.easeInOut(duration: 0.2), value: model.banner)
        }
    }
}

extension View {
    func toastHost() -> some View { modifier(ToastHost()) }
}

func b64Image(_ s: String) -> UIImage? {
    let raw: String
    if let r = s.range(of: "base64,") {
        raw = String(s[r.upperBound...])
    } else {
        raw = s
    }
    guard let d = Data(base64Encoded: raw, options: .ignoreUnknownCharacters) else { return nil }
    return UIImage(data: d)
}
