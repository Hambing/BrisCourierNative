import SwiftUI
import Shared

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

    static let brandBg = Color(hex: 0x0E1621)
    static let cardBg = Color(hex: 0x1A2432)
    static let cardLine = Color(hex: 0x2A3A4D)
    static let brandAccent = Color(hex: 0xFF8A3D)
    static let brandBlue = Color(hex: 0x3D9BFF)
    static let brandGreen = Color(hex: 0x2FBF71)
    static let brandRed = Color(hex: 0xE5534B)
    static let textSub = Color(hex: 0x9FB0C0)
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = .brandAccent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(configuration.isPressed ? 0.72 : 1.0))
            )
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.cardLine, lineWidth: 1)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.cardBg)
                    )
            )
            .opacity(configuration.isPressed ? 0.7 : 1.0)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.cardLine, lineWidth: 1)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct BannerView: View {
    let text: String
    var color: Color = .brandRed
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(color == .brandRed ? Color(hex: 0xFFFFFF) : Color(hex: 0xFFFFFF))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.88)))
    }
}

struct FieldBox: View {
    let title: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(.textSub)
            Group {
                if secure {
                    SecureField("", text: $text)
                } else {
                    TextField("", text: $text)
                        .keyboardType(keyboard)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            .font(.system(size: 16))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0B121B)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.cardLine, lineWidth: 1))
        }
    }
}