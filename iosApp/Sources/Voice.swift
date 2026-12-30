import Foundation
import AVFoundation
import AudioToolbox
import UIKit

/// 语音播报（导航 / 扫码 / 到站通知共用）
final class SpeechEngine {
    static let shared = SpeechEngine()
    private let synth = AVSpeechSynthesizer()
    private var lastText = ""
    private var lastAt = Date.distantPast

    private var voiceLang: String {
        switch AppLang.current {
        case "en": return "en-AU"
        case "zh-Hant": return "zh-TW"
        default: return "zh-CN"
        }
    }

    func speak(_ text: String, force: Bool = false, minGap: TimeInterval = 1.2) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        let now = Date()
        if !force {
            if now.timeIntervalSince(lastAt) < minGap { return }
            if t == lastText && now.timeIntervalSince(lastAt) < 8 { return }
        }
        lastText = t
        lastAt = now
        let u = AVSpeechUtterance(string: t)
        u.voice = AVSpeechSynthesisVoice(language: voiceLang)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        lastText = ""
        lastAt = Date.distantPast
    }
}

enum ScanFeedback {
    /// 成功：短促蜂鸣 + 轻振动
    static func success() {
        AudioServicesPlaySystemSound(1057)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// 失败：双振 + 错误音
    static func failure() {
        AudioServicesPlaySystemSound(1053)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
