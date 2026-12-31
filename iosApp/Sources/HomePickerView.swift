import SwiftUI
import MapKit

/// D3 家庭地址设置：地址搜索 → 选择 → 可选定位反查 → 保存
struct HomePickerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [GeoPlace] = []
    @State private var searching = false
    @State private var address = ""
    @State private var suburb = ""
    @State private var stateName = ""
    @State private var postcode = ""
    @State private var lat: Double = 0
    @State private var lng: Double = 0
    @State private var placeId = ""
    @State private var saving = false
    @State private var errorMsg = ""
    @State private var hint = ""
    @State private var showMap = false
    @State private var mapLat: Double = -33.8688
    @State private var mapLng: Double = 151.2093
    @State private var resolvingPin = false

    var body: some View {
        let p = model.p
        ZStack {
            p.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(tr("家庭地址", "家庭地址", "Home address"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.text)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("取消", "取消", "Cancel")).font(.system(size: 14)).foregroundColor(p.sub)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !errorMsg.isEmpty {
                            BannerView(text: errorMsg, color: p.red)
                        }
                        if !hint.isEmpty {
                            Text(hint).font(.system(size: 12)).foregroundColor(p.accent)
                        }

                        // 搜索
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("搜索地址", "搜尋地址", "Search address"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.text)
                            HStack(spacing: 8) {
                                TextField(tr("输入街道、门牌或区名", "輸入街道、門牌或區名", "Street, number or suburb"), text: $query)
                                    .autocapitalization(.words)
                                    .disableAutocorrection(true)
                                    .font(.system(size: 14))
                                    .foregroundColor(p.text)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.field))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(p.line, lineWidth: 1))
                                Button {
                                    Task { await doSearch() }
                                } label: {
                                    if searching {
                                        ProgressView().tint(.white).frame(width: 60)
                                    } else {
                                        Text(tr("搜索", "搜尋", "Search"))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.accent))
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(searching)
                            }
                            Button {
                                Task { await useCurrentLocation() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "location.fill")
                                    Text(tr("使用当前位置反查地址", "使用目前位置反查地址", "Use current location"))
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(p.blue)
                            }
                            .buttonStyle(.plain)

                            if !results.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                                        Button {
                                            Task { await choose(r) }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(r.label).font(.system(size: 13, weight: .medium)).foregroundColor(p.text)
                                                let sub = [r.suburb, r.stateName, r.postcode].filter { !$0.isEmpty }.joined(separator: " ")
                                                if !sub.isEmpty {
                                                    Text(sub).font(.system(size: 11)).foregroundColor(p.sub)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(9)
                                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.card))
                                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(p.line, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .card(p)

                        // 地址详情
                        VStack(alignment: .leading, spacing: 10) {
                            FieldBox(title: tr("街道地址", "街道地址", "Street address"), text: $address, placeholder: "12 Example St")
                            HStack(spacing: 8) {
                                FieldBox(title: tr("区/城市", "區/城市", "Suburb"), text: $suburb)
                                FieldBox(title: tr("州", "州", "State"), text: $stateName)
                            }
                            FieldBox(title: tr("邮编", "郵遞區號", "Postcode"), text: $postcode, keyboard: .numbersAndPunctuation)
                            if lat != 0 || lng != 0 {
                                Text(tr("坐标：\(String(format: "%.6f", lat)), \(String(format: "%.6f", lng))", "座標：\(String(format: "%.6f", lat)), \(String(format: "%.6f", lng))", "Coords: \(String(format: "%.6f", lat)), \(String(format: "%.6f", lng))"))
                                    .font(.system(size: 11))
                                    .foregroundColor(p.sub)
                            }
                        }
                        .card(p)

                        // P1-40 地图选点 + 拖拽图钉微调
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(tr("地图选点", "地圖選點", "Pick on map"))
                                    .font(.system(size: 13, weight: .semibold)).foregroundColor(p.text)
                                Spacer()
                                Button {
                                    if !showMap {
                                        mapLat = lat != 0 ? lat : model.myLat
                                        mapLng = lng != 0 ? lng : model.myLng
                                        if mapLat == 0 && mapLng == 0 { mapLat = -33.8688; mapLng = 151.2093 }
                                    }
                                    showMap.toggle()
                                } label: {
                                    Text(showMap ? tr("收起地图", "收起地圖", "Hide map") : tr("打开地图微调图钉", "開啟地圖微調圖釘", "Open map"))
                                        .font(.system(size: 12, weight: .semibold)).foregroundColor(p.blue)
                                }.buttonStyle(.plain)
                            }
                            if showMap {
                                ZStack {
                                    HomeMapPicker(lat: mapLat, lng: mapLng, onCenter: { la, ln in
                                        mapLat = la
                                        mapLng = ln
                                    })
                                    .frame(height: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(spacing: 0) {
                                        Image(systemName: "mappin.circle.fill")
                                            .font(.system(size: 34))
                                            .foregroundColor(p.red)
                                            .shadow(radius: 2)
                                        Image(systemName: "circle.fill").font(.system(size: 6)).foregroundColor(.black.opacity(0.5))
                                        Spacer().frame(height: 26)
                                    }
                                    .allowsHitTesting(false)
                                }
                                Text(tr("拖动地图让红色图钉对准家门口，再点下方按钮确认", "拖動地圖讓紅色圖釘對準家門口，再點下方按鈕確認", "Drag the map to put the red pin on your door, then confirm."))
                                    .font(.system(size: 11)).foregroundColor(p.sub)
                                HStack(spacing: 8) {
                                    ActionBtn(title: resolvingPin ? tr("解析中…", "解析中…", "Resolving…") : tr("用图钉位置确认地址", "用圖釘位置確認地址", "Use pin location"), color: p.green, filled: true, disabled: resolvingPin) {
                                        Task { await confirmPin() }
                                    }
                                    ActionBtn(title: tr("用图钉设置坐标即可", "用圖釘設定座標即可", "Use pin coordinates only"), color: p.blue) {
                                        lat = mapLat
                                        lng = mapLng
                                        placeId = ""
                                        hint = tr("已更新坐标：\(String(format: "%.6f", lat)), \(String(format: "%.6f", lng))", "已更新座標：\(String(format: "%.6f", lat)), \(String(format: "%.6f", lng))", "Coordinates updated")
                                    }
                                }
                                Text(tr("图钉：\(String(format: "%.6f", mapLat)), \(String(format: "%.6f", mapLng))", "圖釘：\(String(format: "%.6f", mapLat)), \(String(format: "%.6f", mapLng))", "Pin: \(String(format: "%.6f", mapLat)), \(String(format: "%.6f", mapLng))"))
                                    .font(.system(size: 11, design: .monospaced)).foregroundColor(p.sub)
                            }
                        }
                        .card(p)

                        Button {
                            Task { await save() }
                        } label: {
                            if saving {
                                ProgressView().tint(.white)
                            } else {
                                Text(tr("保存家庭地址", "儲存家庭地址", "Save home"))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(color: p.green, disabled: saving || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                        .disabled(saving || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Text(tr("地址来自服务端标准地址搜索；保存后用于路线结束时询问是否回家。", "地址來自服務端標準地址搜尋；儲存後用於路線結束時詢問是否回家。", "Address comes from the server's standard address search; used to ask about heading home after a route."))
                            .font(.system(size: 12))
                            .foregroundColor(p.sub)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
        }
        .onAppear {
            if let h = model.bundle?.home {
                if address.isEmpty { address = h.address }
                if suburb.isEmpty { suburb = h.suburb }
                if stateName.isEmpty { stateName = h.stateName }
                if postcode.isEmpty { postcode = h.postcode }
                lat = h.lat
                lng = h.lng
                placeId = h.placeId
            }
        }
    }

    private func doSearch() async {
        errorMsg = ""
        hint = ""
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            errorMsg = tr("请输入搜索关键词", "請輸入搜尋關鍵字", "Enter a search keyword")
            return
        }
        searching = true
        results = await model.geoSearch(q)
        searching = false
        if results.isEmpty {
            hint = tr("未找到匹配地址，请换个关键词或手动填写", "未找到符合地址，請換個關鍵字或手動填寫", "No match found. Try another keyword or fill manually.")
        }
    }

    private func choose(_ r: GeoPlace) async {
        hint = ""
        var place = r
        if place.lat == 0 && place.lng == 0 && !place.placeId.isEmpty {
            if let resolved = await model.geoResolve(place.placeId) {
                place = resolved
                if place.line1.isEmpty { place = GeoPlace(label: r.label, line1: r.line1, suburb: r.suburb, stateName: r.stateName, postcode: r.postcode, lat: place.lat, lng: place.lng, placeId: place.placeId.isEmpty ? r.placeId : place.placeId) }
            }
        }
        address = place.line1
        if place.suburb.isEmpty == false { suburb = place.suburb }
        if place.stateName.isEmpty == false { stateName = place.stateName }
        if place.postcode.isEmpty == false { postcode = place.postcode }
        lat = place.lat
        lng = place.lng
        placeId = place.placeId.isEmpty ? r.placeId : place.placeId
        results = []
        query = ""
    }

    private func useCurrentLocation() async {
        errorMsg = ""
        hint = tr("正在获取当前位置…", "正在取得目前位置…", "Getting current location…")
        model.locator.requestOnce()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        if !model.hasLocationFix {
            hint = ""
            errorMsg = tr("尚未获取到定位，请确认已授权定位权限后重试", "尚未取得定位，請確認已授權定位權限後重試", "No location yet. Allow location access and try again.")
            return
        }
        if let g = await model.geoReverse(lat: model.myLat, lng: model.myLng) {
            address = g.line1
            if g.suburb.isEmpty == false { suburb = g.suburb }
            if g.stateName.isEmpty == false { stateName = g.stateName }
            if g.postcode.isEmpty == false { postcode = g.postcode }
            lat = model.myLat
            lng = model.myLng
            placeId = g.placeId
            hint = tr("已填入当前位置附近地址，请核对门牌号", "已填入目前位置附近地址，請核對門牌號", "Filled nearby address; check the street number.")
        } else {
            hint = ""
            errorMsg = tr("地址反查失败，请手动搜索", "地址反查失敗，請手動搜尋", "Reverse geocoding failed. Search manually.")
        }
    }

    private func confirmPin() async {
        errorMsg = ""
        resolvingPin = true
        defer { resolvingPin = false }
        if let g = await model.geoReverse(lat: mapLat, lng: mapLng) {
            if !g.line1.isEmpty { address = g.line1 }
            if !g.suburb.isEmpty { suburb = g.suburb }
            if !g.stateName.isEmpty { stateName = g.stateName }
            if !g.postcode.isEmpty { postcode = g.postcode }
            if !g.placeId.isEmpty { placeId = g.placeId }
            lat = mapLat
            lng = mapLng
            hint = tr("已用图钉位置解析地址，请核对门牌号后保存", "已用圖釘位置解析地址，請核對門牌號後儲存", "Address filled from pin; check street number and save.")
        } else {
            lat = mapLat
            lng = mapLng
            errorMsg = tr("图钉位置地址解析失败，可手动填写地址并只保存坐标", "圖釘位置地址解析失敗，可手動填寫地址並只儲存座標", "Reverse geocoding failed; fill address manually and save coordinates.")
        }
    }

    private func save() async {
        errorMsg = ""
        saving = true
        defer { saving = false }
        let r = await model.saveHome(address: address, suburb: suburb, stateName: stateName, postcode: postcode, lat: lat, lng: lng, placeId: placeId)
        if r.0 {
            model.flash(r.1)
            dismiss()
        } else {
            errorMsg = r.1
        }
    }
}

// MARK: - 家庭地址地图选点（P1-40）

private struct HomeMapPicker: UIViewRepresentable {
    let lat: Double
    let lng: Double
    let onCenter: (Double, Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCenter: onCenter) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.pointOfInterestFilter = .excludingAll
        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lng), span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.onCenter = onCenter
        // 外部坐标（如定位/已保存地址）变化时移动地图，但不干涉用户拖动
        let cur = map.region.center
        if abs(cur.latitude - lat) > 0.0003 || abs(cur.longitude - lng) > 0.0003 {
            if !context.coordinator.userDragging {
                map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lng), span: map.region.span), animated: true)
            }
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onCenter: (Double, Double) -> Void
        var userDragging = false
        init(onCenter: @escaping (Double, Double) -> Void) { self.onCenter = onCenter }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            if let v = mapView.subviews.first, let gesture = v.gestureRecognizers?.first(where: { $0.state == .began || $0.state == .changed }) {
                userDragging = gesture.state == .began || gesture.state == .changed
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let c = mapView.region.center
            userDragging = false
            onCenter(c.latitude, c.longitude)
        }
    }
}
