# 原生 iOS 脚夫端 2.3.0 事实任务清单（P0→P2 全量整改）

- 来源：`docs/06-native-vs-web-gap-recheck.md`（30 项：P0 12 项、P1 14 项、P2 4 项）
- 目标版本：**2.3.0**（build 3），产出：`artifacts/BrisCourierNative/2.3.0/BrisCourier-unsigned.ipa`
- 核对方式：代码逐项对照 + shared 单测 + GitHub Actions macOS 编译归档；状态 `[ ]/[x]` 带证据。

## P0（12 项）

- [x] P0-1 服务端导航会话：接入 `nav/preflight`、`nav/route`、`nav/sync`、`nav/progress`、`nav/session`(GET/POST)、`nav/action`、`nav/group-stops`；启动/恢复/退出与服务器同步；进度由服务端裁决
  - 证据：新增 `NavEngine.swift`（`NavController.start/exit/finish/tick/sendProgress/applyProgress/replans/saveSession(force:)/restoreIfNeeded/syncStops/markArrived/holdCurrent/releaseHold/appendHome/fetchRoute`）；`CourierClient.kt` 新增 `getRaw/postRaw`；`AppModel` 持有 `nav` 并在 `enterMainAfterBundle` 调 `loadRules(force:true)` + `nav.restoreIfNeeded()`；`NavView` 导航中界面/退出确认；`RouteView` 锁定态。
- [x] P0-2 路线几何与转向引导：MKMapView 画 polyline、步进步骤/距离/下一转/剩余里程 ETA
  - 证据：`RouteMapView.swift`（MKPolyline + 站点/客户/事件/自身标注 + follow/headingUp/fitToken）；`NavModels.swift` `NavGeo.parseRoute/project/haversine/instruction`；`NavEngine.updateGuide/updateStopDistance`；`NavView.guideCard`（转向箭头+距离+剩余里程/分钟）。
- [x] P0-3 偏航检测与自动重算：按 navPolicy 阈值 + 服务端 `offRoute.confirmed` 触发重算并播报
  - 证据：`NavEngine.updateGuide`（`proj.dist > rules.offRouteM`）、`localOffRouteConfirmed`（`offRouteConfirmMs` / `offRouteHardM`）、`applyProgress` 读取 `offRoute.confirmed`/`reroute`、`maybeReroute`（`rerouteCooldownMs`）、`replan(auto:avoidEvents:)`；`NavView` 显示偏航/重算中。
- [x] P0-4 语音导航：AVSpeechSynthesizer 播报转向/距离/到站/离站/偏航/限速/到站通知
  - 证据：`Voice.swift` `SpeechEngine.shared.speak(_:force:minGap:)`（按 `AppLang.current` 选 zh-CN/zh-TW/en-AU）；`NavEngine` 开始/转向/偏航/重算/到站/下一站/暂缓/限速（`speedVoiceIntervalMs`，≥30km/h）/到站通知/恢复播报。
- [x] P0-5 到站通知：`arrival-notice/sync` 轮询 + `needEvaluate→evaluate` + 播报/状态展示
  - 证据：`NavEngine.arrivalTick`（每 5s，`arrivalNoticeEnabled`）→ `applyArrival`（`arrivalInfo`，`arrivalSeen` 去重播报）；`NavView.statusRow` 显示到站通知卡（客户名 + 已接听/通知中）。
- [x] P0-6 客户实时位置：导航中按 `customerPollMs` 轮询 `customer-locations?orderNos=` 并在地图/卡片显示
  - 证据：`NavEngine.tick` 按 `rules.customerPollMs` 调 `pollCustomer`（取当前及后续最多 10 站、≤40 单）；`mapPins` 增加 `customer` 标注；`NavView.statusRow` 客户位置共享卡 + 打开地图。
- [x] P0-7 交通事件与避堵：`traffic/events?bbox=` + `traffic/plan annotate` 展示事件/数量并可重算避堵
  - 证据：`NavEngine.tick` 每 60s `refreshTraffic`（bbox 由路线坐标计算 → `traffic/events`，本地 30m 判定 + `traffic/plan {action:"annotate"}` 校正 `trafficOnRoute`）；`mapPins` 增加 `traffic` 标注；`avoidTrafficAndReplan` → `replan(avoidEvents:)`；`NavView.statusRow` 显示事件数与"避开拥堵重算"。
- [x] P0-8 导航前置校验：未取货禁止导航；`previewGroup=deferred` 待客服确认禁止导航（路线页/导航页/AppModel 三处）
  - 证据：`RouteView.precheck/previewPlan/startNav`；`NavEngine.start` 二次拦截（未取货、`previewGroup=="deferred" && !isRedeliveryReady`、`rules.navEnabled`、`nav/preflight` blockers）；`RouteView` 卡片红字提示。
- [x] P0-9 导航中路线页锁单：路线页显示锁定态（不可勾选/调序），导航中显示"导航中·顺序已锁定"
  - 证据：`RouteView.body` 按 `nav.active` 切换 `lockedSection`（"导航中 · 顺序已锁定"+ 站点状态 + 暂缓恢复 + 回家 + 返回导航）/ `normalSection`；波次 chips 禁用；`TasksView.tripRow` 导航中禁用。
- [x] P0-10 服务端规则 `/api/courier/rules`：拉取并应用 warehouse/navPolicy/dispatch/location/arrivalNotice；自助接单等以 rules 为准
  - 证据：`NavModels.swift` `SRules(raw:)`；`AppModel.loadRules(force:)/loadRulesIfNeeded`（`GET raw rules`，解 `rules` 子对象）、`selfClaimEnabled = rules.selfClaimEnabled ?? bundle`、`warehouseCoords` 优先 rules；`enterMainAfterBundle` 调 `loadRules(force:true)`；`ScanView/RouteView/NavEngine` 使用 rules。
- [x] P0-11 扫码支持 Code39：AV 元数据类型加 `.code39`（+QR）
  - 证据：`ScanView.swift` `ScannerEngine.configureAndRun`：`[.qr, .code39].filter { out.availableMetadataObjectTypes.contains($0) }`。
- [x] P0-12 定位跟随服务端规则：`location.enabled` 控制开关可用；`uploadIntervalMs` 周期采样（静止也上报）；队列上限与退避
  - 证据：`AppModel.locationTick`（按 `uploadIntervalMs` 周期 `locator.requestOnce()` + 入队 + flush）、`appendLocationPoint`（`max(50, locationQueueMax)` 截断 + 8m 去重）、`restoreLocationSharing/setLocationSharing` 尊重 `rules.locationEnabled`；`MeView.locationCard` 关闭时 Toggle 禁用并显示"实时定位暂关闭"。

## P1（14 项）

- [x] P1-13 路线起点用 15 分钟内本机定位，否则仓库
  - 证据：`AppModel.freshFix(maxAge:900)`（`lastFixAt` 新鲜度 + `warehouseCoords`）；`RouteView.previewPlan` 与 `NavEngine.start/replan/restore` 均用之。
- [x] P1-14 本趟选择自动保存（勾选即保存）+ 任务页"加入本趟配送"勾选
  - 证据：`RouteView.scheduleTripSave`（150ms 防抖 `saveTripSelection`）；`TasksView.toggleTrip/syncTripFromBundle`（`tripSel` + 150ms 防抖保存）+ `TaskCardRow.tripRow`（"加入本趟配送（整包一个停靠点）"勾选，导航中禁用）。
- [x] P1-15 手动排序：进入时拉取 `task-order` 决定 manualOrder、导航中禁调序、新增"恢复默认排序"
  - 证据：`RouteView.loadWave` 拉 `fetchTaskOrder` 决定 `manualMode/localOrder`；卡片上移/下移 `move()` 保存 `saveTaskOrder`；`恢复默认排序` → `saveTaskOrder(keys: [])`；导航中只显示 `lockedSection` 无调序入口。
- [x] P1-16 测试模式专属"⚡ 测试：一键全部取货"；普通模式只保留批量取货（移除常显一键取货）
  - 证据：`TasksView.batchBar`：常显仅"全选待取/批量取货"，"⚡ 测试：一键全部取货（N 包 / M 单）"仅在 `bundle.isTestMode || model.testMode` 显示。
- [x] P1-17 扫码交互：自助接单标题/语音/文案、订单号→包裹号、重复扫码提示、蜂鸣/振动、错误码映射、按 packageNo 计数
  - 证据：`ScanView.swift` 重写（标题/徽标按 `selfClaimEnabled`；成功显示 `orderNo → packageNo` +（自助接单）；`alreadyPicked` 提示"已取货，无需重复扫码"；`countedKeys` 按 packageNo/raw 去重计数；`scanErrorText` 映射 7 类错误码；`ScanFeedback.success/failure`）。
- [x] P1-18 新订单提醒：前台 toast/顶部横幅 + 提示音 + 本地通知（后台轮询不可行处注明）
  - 证据：`AppModel.applyBundle` 设 `newOrderBanner`（8s 自动清除）+ `NotificationManager.notifyNewOrders`（系统通知+铃声）；`MainTabView` 顶部横幅；后台不轮询属 iOS 限制（主循环 `!appActive` 暂停，回前台 `onAppActive` 立即刷新），已在新单横幅与注释注明。
- [x] P1-19 单包导航入口：按本趟勾选/可派清单，过滤待客服确认与未取货并提示
  - 证据：路线页 `selectedCards` 仅取本趟勾选；`RouteView.precheck` 拦截未取货/待客服确认并提示；`NavEngine.start(waveKey:cards:keepOrder:)` 由选中集合驱动。
- [x] P1-20 任务卡信息：波次分隔条、tier 徽标、历史/次日/优先提示条、待补橙框、空态扫码入口
  - 证据：`TasksView.cardGroups` + 波次分隔条（波次名·状态·包数）；`TaskCardRow.header` 增加 `Tier` Pill；`hintBars`（历史单/次日单/⚡加急）；`needsFix` 橙色描边 + "📷 待补照片 · 立即补传照片"条。
- [x] P1-21 未送达：等待定位结果再提交、备注截 300 字、现场照失败提示仍继续暂缓
  - 证据：`AppModel.undeliverCard`（提交前定位缺失或 >30s 时 `requestOnce` + 等待 1.2s；`note` 截 300 字；现场照失败记 `photoFailNote` 并在成功文案后附注）。
- [x] P1-22 离线暂缓队列按规则上限 + `clientAttemptId` 去重
  - 证据：`AppModel.enqueueUndelivered`（按 bodyJson/`clientAttemptId` 去重，按 `rules.undeliveredQueueMax` 截断）。
- [x] P1-23 凭证照片压缩改 1200px / 0.68
  - 证据：`Components.swift` `PhotoAttachRow` 压缩参数 1200 / 0.68（`AppModel` 同参）。
- [x] P1-24 未送达原因文案对齐网页（客人不在/无人应答、电话无人接、地址无法进入、客人要求改时间、其他）
  - 证据：`Components.swift` `undeliverReasons()` 文案（code 保持一致）。
- [x] P1-25 固定脚夫退出后回固定账号 tab 并提示
  - 证据：`AppModel.logout()`（记录 `wasFixed`，固定脚夫 → `loginTab = .fixed` + `fixedNotice = "已退出登录，请重新登录固定脚夫账号"` + 回填 `account`）；`MeView` 退出确认文案同步。
- [x] P1-26 我的页统计口径对齐：已完成订单数、签收凭证数、账号/邮箱行
  - 证据：`ServerModels.swift` `SBundle.allFinishedOrderCount/allSignedPhotoCount`；`MeView.infoCard` 显示"已完成订单数/签收凭证数/今日完成/今日签收照片"与账号行（非固定账号无账号时显示"流动脚夫"，固定账号显示类型）；服务端未返回邮箱字段，暂以账号行呈现。

## P2（4 项）

- [x] P2-27 三套主题对齐网页色板与 key：classic / bris(浅色珊瑚红+紫) / fresh(薄荷绿白)，兼容旧 key `light`，主题名三语
  - 证据：`Palette.swift` 重写（keys classic/bris/fresh + 色值；`normalize("light")→"fresh"`；主题名 tr 三语）；`BrisCourierApp` 按 classic=dark 其余=light；`AppModel.themeKey/setTheme` 归一化。
- [x] P2-28 凭证弹窗：动态按钮文案（含"需收现金"）、"仅保存照片"、暂缓按钮、包内订单号折叠区
  - 证据：`DeliverSheet.swift` `primaryLabel`（"确认整包到货（N 单）· 需收现金"/"确认到货 · 需收现金"/N 单等）、"仅保存照片"（`savePhotosOnly` 调 `addProofs`）、"整包暂时无法交付（客人不在等）"→`UndeliverSheet`；`ordersExpanded` 包内订单折叠区；`ProofSheet` 上传按钮文案"仅保存照片"。
- [x] P2-29 扫码语音细节：成功先蜂鸣再播报，重复/失败播报各自文案
  - 证据：`ScanView.applyResult`：成功 `ScanFeedback.success()`（蜂鸣+触感）先于/伴随 `SpeechEngine` 播报；重复码播报"已取货，无需重复扫码"；失败 `ScanFeedback.failure()`（双振+错误音）+ 对应错误文案；扫码页提供语音开关与试听。
- [x] P2-30 补传视觉与空态入口：needsFix 橙色边框；空态"📷 扫码接单/扫码取货"按钮
  - 证据：`TaskCardRow.body` needsFix 橙框（`fixColor`）；`TasksView.emptyView` 空态按钮（按 `selfClaimEnabled` 显示"📷 扫码接单/扫码取货"）；`proofRow` 补传按钮"📷 立即补传照片"。

## 交付核对

- [x] V-1 shared 单测通过（`:shared:testDebugUnitTest`）
  - 证据：2026-12-30 本地 `BUILD SUCCESSFUL`（修 Kotlin KDoc 中 `/*` 触发嵌套注释问题后通过）。
- [x] V-2 GitHub Actions iOS 构建归档通过
  - 证据：run `52792730704`（commit `bcb7110`，runner 改为 `macos-15` 后一次通过；此前 `macos-latest` 两次 15 分钟无 runner 被平台取消，非编译失败）。步骤：Shared.framework → xcodegen → Archive(unsigned) → Package unsigned IPA → upload-artifact 全部 success。
- [x] V-3 IPA 下载到 `artifacts/BrisCourierNative/2.3.0/`
  - 证据：`artifacts/BrisCourierNative/2.3.0/BrisCourier-unsigned.ipa`（2,137,604 字节，artifact `bris-courier-ios-unsigned-ipa` id `18258193281`）。
- [x] V-4 逐项回填本台账 + 汇报

## 与网页端的已知差异说明（iOS 平台限制）

- 切后台后主循环暂停（iOS 后台网络/定时器限制）：新单轮询、nav/progress 定时上报不在后台运行；后台期间仅系统定位回调继续采集轨迹点（`UIBackgroundModes location`），回前台 `onAppActive` 后立即心跳/刷新并恢复 `nav.tick()` 进度上报。
- 到站通知为服务端会话状态 + 本机语音播报/状态回显，不含网页端录音回放链路。
