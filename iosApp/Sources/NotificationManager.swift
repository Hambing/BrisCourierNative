import Foundation
import UserNotifications
import AudioToolbox

/// D2 新订单提醒：系统通知 + 响铃 + 振动。
final class NotificationManager {
    static let shared = NotificationManager()
    private(set) var authorized = false

    func requestPermission(_ done: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            DispatchQueue.main.async {
                self.authorized = ok
                done?(ok)
            }
        }
    }

    func refreshStatus(_ done: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
                self.authorized = ok
                done?(ok)
            }
        }
    }

    func notifyNewOrders(count: Int, body: String) {
        if count > 0 {
            let content = UNMutableNotificationContent()
            content.title = tr("收到新订单", "收到新訂單", "New orders")
            content.body = body
            content.sound = .default
            let req = UNNotificationRequest(
                identifier: "bris-order-\(Date().timeIntervalSince1970)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        }
        ring()
    }

    func ring() {
        AudioServicesPlaySystemSound(1007)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}