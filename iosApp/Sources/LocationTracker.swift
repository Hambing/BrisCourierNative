import Foundation
import CoreLocation

/// C4 定位采集：CoreLocation 实时定位 + 后台定位（需 Info.plist UIBackgroundModes=location）。
/// 回调原始点给 AppModel 做缓冲与 location/track 批量上报。
final class LocationTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var lastLat: Double = 0
    private(set) var lastLng: Double = 0
    private(set) var lastAcc: Double = 0
    private(set) var hasFix: Bool = false
    private(set) var authDenied: Bool = false

    var onPoint: ((Double, Double, Double, Double, Double) -> Void)?

    private var running = false
    private var askedAlways = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
    }

    func start() {
        running = true
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            handleAuth(status)
        }
    }

    func stop() {
        running = false
        manager.stopUpdatingLocation()
    }

    /// 单次定位（未开启共享时给导航/未送达/家庭地址取一个当前位置）
    func requestOnce() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedAlways || status == .authorizedWhenInUse {
            authDenied = false
            if !running { manager.requestLocation() }
        } else {
            authDenied = true
        }
    }

    private func handleAuth(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedAlways:
            authDenied = false
            if running { manager.startUpdatingLocation() }
        case .authorizedWhenInUse:
            authDenied = false
            if running {
                manager.startUpdatingLocation()
                // 需要切后台继续上报时升级为 Always（系统二次弹窗）
                if !askedAlways {
                    askedAlways = true
                    manager.requestAlwaysAuthorization()
                }
            }
        case .denied, .restricted:
            authDenied = true
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        handleAuth(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let acc = loc.horizontalAccuracy
        if acc < 0 { return }
        lastLat = loc.coordinate.latitude
        lastLng = loc.coordinate.longitude
        lastAcc = acc
        hasFix = true
        onPoint?(lastLat, lastLng, acc, max(0, loc.speed), loc.course >= 0 ? loc.course : 0)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 忽略偶发定位失败，等待下一次回调
    }
}