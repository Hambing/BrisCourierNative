import SwiftUI

/// 三套界面主题（P2-27 对齐网页色板）：classic 深色经典 / bris 浅色珊瑚红+紫 / fresh 薄荷绿白。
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
            key: "classic", name: tr("深色经典", "深色經典", "Classic Dark"),
            bg: Color(hex: 0x0E1621), card: Color(hex: 0x1A2432), field: Color(hex: 0x0B121B),
            line: Color(hex: 0x2A3A4D), text: .white, sub: Color(hex: 0x9FB0C0),
            accent: Color(hex: 0xFF8A3D), blue: Color(hex: 0x3D9BFF), green: Color(hex: 0x2FBF71), red: Color(hex: 0xE5534B)
        ),
        AppPalette(
            key: "bris", name: tr("BRIS 品牌", "BRIS 品牌", "BRIS Brand"),
            bg: Color(hex: 0xEFE7E4), card: Color(hex: 0xFFFFFF), field: Color(hex: 0xF7F0ED),
            line: Color(hex: 0xE4D3CE), text: Color(hex: 0x2B1B33), sub: Color(hex: 0x7A6673),
            accent: Color(hex: 0xF36462), blue: Color(hex: 0x522566), green: Color(hex: 0x1F9D6B), red: Color(hex: 0xC8393E)
        ),
        AppPalette(
            key: "fresh", name: tr("清新浅色", "清新淺色", "Fresh Light"),
            bg: Color(hex: 0xF4FBF8), card: Color(hex: 0xFFFFFF), field: Color(hex: 0xEAF5F1),
            line: Color(hex: 0xD3E7DF), text: Color(hex: 0x12312B), sub: Color(hex: 0x5B7A72),
            accent: Color(hex: 0x0F8F7B), blue: Color(hex: 0x1E73D8), green: Color(hex: 0x0F8F7B), red: Color(hex: 0xC93B34)
        ),
    ]

    /// 兼容旧版本保存的 `light` key → `fresh`
    static func normalize(_ key: String) -> String {
        if key == "light" { return "fresh" }
        return all.contains(where: { $0.key == key }) ? key : "classic"
    }

    static func by(_ key: String) -> AppPalette {
        let k = normalize(key)
        return all.first { $0.key == k } ?? all[0]
    }
}
