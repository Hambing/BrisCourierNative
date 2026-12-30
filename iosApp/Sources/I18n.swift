import Foundation

/// 多语言（D6）：简 / 繁 / EN，语言选择存 UserDefaults，视图通过 AppModel 的 @Published language 触发刷新。
enum AppLang {
    static let key = "bris_lang"
    static let options: [(id: String, label: String)] = [
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("en", "English"),
    ]

    static var current: String {
        let v = UserDefaults.standard.string(forKey: key) ?? "zh-Hans"
        return ["zh-Hans", "zh-Hant", "en"].contains(v) ? v : "zh-Hans"
    }

    static func set(_ id: String) {
        UserDefaults.standard.set(id, forKey: key)
    }

    static var isEnglish: Bool { current == "en" }
    static var isHant: Bool { current == "zh-Hant" }
}

/// 三语文本：tr("简体", "繁體", "English")；只填两参时 tr("简体", "English") 不常用，统一三参。
func tr(_ zh: String, _ tw: String, _ en: String) -> String {
    switch AppLang.current {
    case "en": return en
    case "zh-Hant": return tw
    default: return zh
    }
}

/// 两参简写：繁体沿用简体，仅英文不同。
func trs(_ zh: String, _ en: String) -> String {
    return AppLang.isEnglish ? en : zh
}