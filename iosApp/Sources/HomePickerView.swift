import SwiftUI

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
