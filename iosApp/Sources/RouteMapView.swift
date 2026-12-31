import SwiftUI
import MapKit

struct MapStopPin: Identifiable, Equatable {
    let id: String
    let lat: Double
    let lng: Double
    let glyph: String
    let kind: String // stop / current / done / hold / customer / traffic / courier
}

struct RouteMapView: UIViewRepresentable {
    var coords: [SNavLatLng]
    var pins: [MapStopPin]
    var courier: SNavLatLng?
    var heading: Double = 0
    var follow: Bool = false
    var headingUp: Bool = false
    var fitToken: Int = 0
    var zoomToken: Int = 0
    var zoomDir: Int = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = false
        map.isRotateEnabled = true
        map.isPitchEnabled = false
        map.showsCompass = true
        map.showsScale = false
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator

        // 1) 路线折线
        let routeKey = "\(coords.count):\(coords.first?.lat ?? 0),\(coords.first?.lng ?? 0):\(coords.last?.lat ?? 0),\(coords.last?.lng ?? 0)"
        if c.routeKey != routeKey {
            c.routeKey = routeKey
            map.removeOverlays(map.overlays)
            if coords.count >= 2 {
                let pts = coords.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                pts.withUnsafeBufferPointer { buf in
                    if let base = buf.baseAddress {
                        map.addOverlay(MKPolyline(coordinates: base, count: pts.count), level: .aboveRoads)
                    }
                }
            }
            c.needsFit = true
        }

        // 2) 站点/客户/交通事件标注
        let pinKey = pins.map { "\($0.id):\($0.kind)" }.joined(separator: "|")
        if c.pinKey != pinKey {
            c.pinKey = pinKey
            map.removeAnnotations(map.annotations.filter { !($0 is CourierAnnotation) })
            for p in pins {
                let a = PinAnnotation()
                a.coordinate = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng)
                a.title = p.glyph
                a.kind = p.kind
                a.glyph = p.glyph
                map.addAnnotation(a)
            }
        }

        // 2.5) 缩放按钮/回正（P1-33）
        if c.lastZoomToken != zoomToken && zoomDir != 0 {
            c.lastZoomToken = zoomToken
            var region = map.region
            let factor = zoomDir > 0 ? 0.55 : 1.8
            region.span.latitudeDelta = max(0.0015, min(30.0, region.span.latitudeDelta * factor))
            region.span.longitudeDelta = max(0.0015, min(30.0, region.span.longitudeDelta * factor))
            map.setRegion(region, animated: true)
        }

        // 3) 自身位置标注（复用同一实例，避免闪烁）
        if let cur = courier, cur.lat != 0 || cur.lng != 0 {
            let coord = CLLocationCoordinate2D(latitude: cur.lat, longitude: cur.lng)
            if let ca = c.courierAnn {
                ca.coordinate = coord
            } else {
                let ca = CourierAnnotation()
                ca.coordinate = coord
                c.courierAnn = ca
                map.addAnnotation(ca)
            }
            if follow {
                let cam = MKMapCamera(lookingAtCenter: coord, fromDistance: 900, pitch: 0, heading: headingUp ? heading : 0)
                map.setCamera(cam, animated: c.lastFollow == false)
                c.lastFollow = true
                c.needsFit = false
            } else if c.lastFollow {
                c.lastFollow = false
                c.needsFit = true
            }
        } else if follow, let first = pins.first(where: { $0.kind == "current" }) ?? pins.first {
            let coord = CLLocationCoordinate2D(latitude: first.lat, longitude: first.lng)
            map.setCenter(coord, animated: true)
        }

        // 4) 初次/重新规划时缩放到整条路线
        if (c.needsFit || c.fitToken != fitToken) && !follow {
            c.fitToken = fitToken
            c.needsFit = false
            if !coords.isEmpty {
                let rect = polylineRect(coords)
                map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 70, left: 40, bottom: 240, right: 40), animated: c.fitToken != fitToken)
            } else if let p = pins.first {
                let coord = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng)
                map.setRegion(MKCoordinateRegion(center: coord, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)), animated: true)
            }
        }
    }

    private func polylineRect(_ cs: [SNavLatLng]) -> MKMapRect {
        var rect = MKMapRect.null
        for c in cs {
            let p = MKMapPoint(CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng))
            rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0))
        }
        if rect.isNull || rect.size.width == 0 { return MKMapRect(origin: rect.origin, size: MKMapSize(width: 5000, height: 5000)) }
        return rect
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var routeKey = ""
        var pinKey = ""
        var fitToken = -1
        var lastZoomToken = 0
        var needsFit = true
        var lastFollow = false
        var courierAnn: CourierAnnotation?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let line = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = UIColor(red: 0.36, green: 0.45, blue: 0.95, alpha: 0.95)
                r.lineWidth = 7
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is CourierAnnotation {
                let id = "courier"
                let v = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView) ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
                v.annotation = annotation
                v.glyphText = "▲"
                v.markerTintColor = UIColor(red: 0.10, green: 0.65, blue: 0.35, alpha: 1)
                v.displayPriority = .required
                return v
            }
            if let pa = annotation as? PinAnnotation {
                let id = "pin"
                let v = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView) ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
                v.annotation = annotation
                v.glyphText = pa.glyph
                v.displayPriority = .required
                switch pa.kind {
                case "current": v.markerTintColor = UIColor.systemOrange
                case "done": v.markerTintColor = UIColor.systemGray
                case "hold": v.markerTintColor = UIColor.systemPurple
                case "customer": v.markerTintColor = UIColor.systemBlue
                case "traffic": v.markerTintColor = UIColor.systemRed
                default: v.markerTintColor = UIColor(red: 0.36, green: 0.45, blue: 0.95, alpha: 1)
                }
                return v
            }
            return nil
        }
    }
}

final class PinAnnotation: MKPointAnnotation {
    var kind = "stop"
    var glyph = ""
}

final class CourierAnnotation: MKPointAnnotation {}
