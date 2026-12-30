import SwiftUI

/// 三套界面主题（D7）：深色经典 / BRIS 品牌 / 清新浅色。
struct AppPalette {
    let key: String
    let name: String
    let bg: Color
    let card: Color
    let field: Color
    let line: Color
    let text: Color
    let sub: Color
    let accent: Color
    let blue: Color
    let green: Color
    let red: Color
}

enum AppThemes {
    static let all: [AppPalette] = [
        AppPalette(
            key: "classic", name: "深色经典",
            bg: Color(hex: 0x0E1621), card: Color(hex: 0x1A2432), field: Color(hex: 0x0B121B),
            line: Color(hex: 0x2A3A4D), text: .white, sub: Color(hex: 0x9FB0C0),
            accent: Color(hex: 0xFF8A3D), blue: Color(hex: 0x3D9BFF), green: Color(hex: 0x2FBF71), red: Color(hex: 0xE5534B)
        ),
        AppPalette(
            key: "bris", name: "BRIS 品牌",
            bg: Color(hex: 0x0F0B1E), card: Color(hex: 0x1C1633), field: Color(hex: 0x120D24),
            line: Color(hex: 0x342A57), text: .white, sub: Color(hex: 0xB5A9D6),
            accent: Color(hex: 0xFFC83D), blue: Color(hex: 0x6EA8FF), green: Color(hex: 0x3DDC97), red: Color(hex: 0xFF5A6E)
        ),
        AppPalette(
            key: "light", name: "清新浅色",
            bg: Color(hex: 0xF4F6F9), card: Color(hex: 0xFFFFFF), field: Color(hex: 0xEEF1F6),
            line: Color(hex: 0xD5DCE6), text: Color(hex: 0x17202B), sub: Color(hex: 0x5D6B7A),
            accent: Color(hex: 0xE86A1C), blue: Color(hex: 0x1E73D8), green: Color(hex: 0x1B9A5A), red: Color(hex: 0xC93B34)
        ),
    ]

    static func by(_ key: String) -> AppPalette {
        all.first { $0.key == key } ?? all[0]
    }
}