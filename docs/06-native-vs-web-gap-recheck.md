# 原生 iOS 脚夫端 vs 网页脚夫端 行为差异复核清单（2026-12-30，2.2.0 代码）

- 对照对象：
  - 网页：`Happin.Depoter/src/Depoter.Modules/Business/Depoter.Business.BRISStore.Courier/wwwroot/courier/app.html`（3.5.6，最后修改 2026-12-30）
  - 原生：`BrisCourierNative/iosApp/Sources/*.swift` + `shared/src/commonMain/.../CourierClient.kt`（v2.2.0 / build 2，commit `66886fd`）
- 结论：上一轮 40 项里"任务/取货/送达/未送达/我的/登录核验"主链路已基本对齐；**剩余差异集中在导航（网页最重的一块）与定位/规则/主题/扫码细节**。以下 30 条按影响面排序。

## P0：影响主流程或服务端状态

| # | 差异 | 网页端行为 | 原生 iOS 现状 | 代码位置 |
|---|---|---|---|---|
| 1 | 原生导航完全没有服务端导航会话 | `nav/preflight` → `nav/route` → `nav/progress` 上报定位 → `nav/session` 持久/恢复 → `nav/action`（hold/release_hold/select_stop/manual_arrive/reorder/append_home） | 只有本地 `navPlan + navIndex`；除 `route/plan` 外不调任何 `nav/*` 接口，导航进度/暂停/顺序服务端都不知情，退出即丢 | `NavView.swift`、`AppModel.startNavigation/advanceNav/endNavigation` |
| 2 | 没有路线几何与转向引导 | `nav/route` 取路线（Mapbox/OSRM/Valhalla），地图画 polyline、转向面板、lane 车道、距离提示 | MapKit 只按经纬度钉站点 annotation，无路线折线、无转向/车道/距离提示 | `NavView.swift:221` 附近 |
| 3 | 没有偏航检测与自动重算 | 按 `rules.navPolicy`（offRouteM/offRouteHardM/offRouteConfirmMs）判定偏航，自动/确认重算并 TTS 播报 | `replanNavigation()` 只在用户点"重新规划"时手工重算 | `AppModel.swift:1522` |
| 4 | 没有语音导航播报 | 转向、距离、到站/离站、偏航、限速语音（按 `speedVoiceIntervalMs`）、多语言读法 | 只有扫码页有 TTS；导航无任何语音 | `ScanView.swift`（仅扫码） |
| 5 | 没有到站通知/客户通话链路 | `arrival-notice/evaluate→sync` 建会话、TTS 播报、客户接听状态回显、录音；`arrival-notice/list` 增量 | 只做 `arrival-notice/list` 与录音播放，不发起/评估/同步 | `AppModel.swift`、`ArrivalRecListView.swift` |
| 6 | 没有客户实时位置 | 导航中每 5–10s `GET customer-locations?orderNos=` 显示客户定位 | 未接入 | — |
| 7 | 没有交通事件/避堵 | `traffic/events` 定时刷新、`traffic/plan` 避开/评分/重算、事件卡片 | 未接入 | — |
| 8 | 未取货也能开始导航 | 路线页：本趟有未取货包裹时只允许预览并提示"N 包未取货"，全部取货后才可点"开始导航"；`navOne` 对 `previewGroup=deferred`（等待客服确认）直接拦截 | `RouteView.startNavigation`/`NavView.startSelected` 无取货校验，未取货/到访不遇待客服确认的包裹也能直接规划并进入导航 | `RouteView.swift:257`、`RouteView.swift:336`、`NavView.swift:174-186`、`AppModel.swift:1484` |
| 9 | 导航中路线页不锁单 | 导航中路线页显示"🔒 导航中·顺序已锁定"（`renderLockedRoute`、`navTripLock`），站点状态保留原位，退出导航才恢复实时路线 | 路线页仍显示可勾选/可调序的实时路线，与导航中会话无关联 | `RouteView.swift` 全文无 `navActive/navLock` 分支 |
| 10 | 没有拉取服务端运行规则 `/api/courier/rules` | 启动/进入时取 `rules`：`warehouse` 覆盖、`navPolicy`（偏航阈值/步行模式速度上限/语音间隔/undeliver 队列上限等）、`dispatch.allowCourierSelfClaim`、`location.enabled/uploadIntervalMs` | 完全不调 `rules`；自助接单等取 bundle.config 旧值；定位/导航参数写死 | 全项目无 `"rules"` 路径 |
| 11 | 扫码只支持二维码 | BarcodeDetector 同时启用 `qr_code` + `code_39`（不支持则 ZXing 兜底，同样含一维码） | `AVCaptureMetadataOutput.metadataObjectTypes = [.qr]`，Code39 一维条码标签扫不出来 | `ScanView.swift:318` |
| 12 | 定位开关不尊重服务端开关/间隔 | `location.enabled!==true` 时按钮禁用显示"实时定位暂关闭"；上传间隔取 `rules.location.uploadIntervalMs`（缺失报错）；有退避与上限 | 永远可开，15s 一批/每批 20 点/最多 3 批/缓冲 400 点写死；静止时（distanceFilter 10m）不再产生点也不上报 | `AppModel.swift:1320-1400`、`LocationTracker.swift:23` |

## P1：行为明显不一致

| # | 差异 | 网页端行为 | 原生 iOS 现状 | 代码位置 |
|---|---|---|---|---|
| 13 | 路线起点 | 用 15 分钟内的本机最近定位，否则仓库坐标 | 只要历史上有过定位就一直用 `myLat/myLng`，旧定位也当起点 | `RouteView.swift:512`、`AppModel.swift:1486` |
| 14 | 本趟选择保存时机 | 勾选即防抖 150ms `POST trip`；任务页卡片也有"加入本趟配送（整包一个停靠点）"勾选 | 只有路线页"保存本趟"按钮；任务页无本趟勾选 | `RouteView.swift:176-179`、`TasksView.swift` 无对应控件 |
| 15 | 手动排序来源/重置 | 用 `GET task-order?waveKey` 判断是否手动排序，`preserveOrder` 沿用；提供"恢复默认排序"；导航中禁排序 | `manualMode` 是页面本地布尔；未拉取已有 task-order 决定模式；无"恢复默认排序"按钮 | `RouteView.swift`、`AppModel.swift:1407` |
| 16 | 测试模式与一键取货 | 普通只有"批量取货"；测试模式才有"⚡ 测试：一键全部取货（N 包 / M 单）" | "一键取货"所有模式常显；测试模式悬浮球只弹说明文字，没有测试取货按钮 | `TasksView.swift:380`、`MainTabView.swift:27-54` |
| 17 | 扫码交互细节 | 自助接单模式标题/按钮/语音为"扫码接单"，成功显示"订单号→包裹号"映射、重复扫提示"已取货，无需重复扫码"、成功蜂鸣+振动、失败双振、`scanErrorText` 错误码映射、本次计数按解析出的 `packageNo` 去重 | 标题固定"扫码取货"；成功仅语音+日志、无蜂鸣/振动；按原始扫码串去重且只要 ok 就 +1，不区分 `alreadyPicked/selfClaimed`；错误直接显示服务端 message | `ScanView.swift:61/245-272` |
| 18 | 新订单提醒范围 | 轮询发现新 `assigned` 订单：toast+双音 beep+振动+标题闪烁+浏览器通知+权限请求；页面隐藏/后台同样不轮询 | 主循环 `!appActive` 直接跳过（切后台不刷新、不提醒）；前台发现新单只弹本地通知+响铃，无 toast/标题提示 | `AppModel.swift:812-852`、`NotificationManager.swift` |
| 19 | 从任务页发起单包导航的入口语义 | `navOne` 用"当前本趟勾选的可派清单"起点与已选集合，且校验到访不遇未确认不可导航、缺 `previewGroup` 报错 | `NavView` 默认勾选逻辑自行拼 `ordered`，不校验 `previewGroup/previewGroup==deferred` | `NavView.swift:92-186` |
| 20 | 任务卡片信息密度 | 波次分隔条（波次·状态·包数）、层级(tier)徽标与"本趟 N 包/盈亏平衡目标/tier/时长"行、历史/次日/优先提示条、收款徽标、合并"同客合包"、导航中已送达/待送达图例、空态"扫码接单"入口 | 每卡有波次名/加急/次日单/历史单 pill，但无分隔条、无 tier 展示（模型已解析 `tier` 未用）、无历史/次日/优先/盈亏提示行、空态无扫码入口 | `TasksView.swift:528-566`、`ServerModels.swift:383-386` |
| 21 | 未送达定位与备注 | 用当前导航定位 `navPos`（必须已有定位才附带）；`note` 截断 300 字；现场照失败 toast 提示"已继续暂缓" | `locator.requestOnce()` 未 await，首次没有定位就不带 lat/lng；`note` 不截断；现场照失败静默忽略 | `AppModel.swift:1193-1247`、`UndeliverSheet.swift` |
| 22 | 离线暂缓队列 | 受 `navPolicy.undeliveredQueueMax` 上限约束，按 `clientAttemptId` 去重 | 队列无上限、无去重（靠服务端幂等兜底） | `AppModel.swift:1181-1269` |
| 23 | 送达凭证照片压缩 | 1200px / jpeg 0.68 | 1280px / 0.7 | `AppModel.swift`、`DeliverSheet.swift` |
| 24 | 未送达原因文案 | "客人不在/无人应答、电话无人接、地址无法进入、客人要求改时间、其他" | "客户不在家、电话无法接通、无法进入、客户要求改期、其他"（code 一致，仅文案不同） | `UndeliverSheet.swift` |
| 25 | 退出登录后的默认页签 | 固定脚夫退出后回固定账号 tab 并提示"已退出登录，请重新登录固定脚夫账号" | `logout()` 一律 `loginTab = .flow`（流动花名） | `AppModel.swift:1832` |
| 26 | 我的页统计口径 | `meDone`=全部 delivered/completed 单数（非今日），`meProofs`=该脚夫凭证条数，另显示登录邮箱 | 本地算"今日完成"（`deliveredAt` 前缀=serverDate）与"今日签收照片"（所有 finished 的 `proofDeliveryCount` 求和，不是今日），没有邮箱/账号行（固定账号显示类型） | `ServerModels.swift:622-630`、`MeView.swift:66-87` |

## P2：界面/主题/细节

| # | 差异 | 网页端行为 | 原生 iOS 现状 | 代码位置 |
|---|---|---|---|---|
| 27 | 三套主题色板不一致 | `classic` 深色经典；`bris` 浅色珊瑚红(#F36462)+紫(#522566)，背景 #EFE7E4；`fresh` 薄荷绿白底 #F4FBF8 + 强调 #0F8F7B | `classic` 近似；`bris` 做成深紫底 #0F0B1E + 金 #FFC83D；`light` 做成了灰白底 #F4F6F9 + 橙 #E86A1C，key 也不是 `fresh`；主题名未三语 | `Palette.swift:19-39` |
| 28 | 送达/凭证弹窗按钮与提示文案 | "确认整包到货（N 单）· 需收现金"、"仅保存照片"、"整包暂时无法交付（客人不在等）"、包内订单号折叠展开 | 文案做了简化（如"确认到货"），无包内订单折叠区/按钮动态文案 | `DeliverSheet.swift`、`ProofSheet` |
| 29 | 扫码语音细节 | 扫码成功先蜂鸣再播报；重复码/失败码分别播报对应文案；语音引擎兼容性提示 | 仅播报，无蜂鸣/兼容性提示 | `ScanView.swift:245-273` |
| 30 | 照片补传视觉提示与空态入口 | 已送达待补照片包卡片用橙色边框 + "📷 立即补传照片"强调；空任务列表在自助接单开启时给"📷 扫码接单"按钮 | 有"待补照片"chip 筛选和"去补照片"入口（ProofSheet 补传），但卡片无 needsFix 橙色边框强调（仅选中态描边）；空态只有"当前筛选下没有任务"文案，没有扫码入口 | `TasksView.swift:387-391`、`TasksView.swift:520-526`、`TasksView.swift:713-740` |

## 已对齐（复核通过，不再列差异）

- 登录/身份：双 tab、花名卡片占用状态+10s 轮询、自拍 1280/0.70（与网页同参）、等待页倒计时与驳回/过期文案、固定账号 7 种 code、401 会话结束映射、flow 重新核实走 `identity/reset`。
- 任务操作：取货确认文案、批量取货、送达 `deliver-package` 一次事务（含交付场景必选、现金单双照必传、普通单可后补、失败进本地补传队列）、未送达 `package/undelivered` 原子暂缓（现场照 `kind=attempt` + 定位 + `clientAttemptId`）、到达 `order/arrived` 带定位、任务完成"是否退出登录"询问。
- 我的页：值班上下线+409 阻塞清单、家庭地址（搜/解析/反查/保存/清除）、WhatsApp 绑定、到货录音列表播放、三语切换、位置共享开关、切换站点、隐藏调试信息。
- 接口覆盖：网页 47 个 `/api/courier/*` 端点中，原生已覆盖除 `nav/*`、`arrival-notice`(evaluate/sync/POST)、`customer-locations`、`traffic/*`、`rules` 之外的 39 个（含 `logout`、`rider-availability`、`session/heartbeat`、`trip`、`task-order`、`route/plan`、`geo/*`、`home`、`whatsapp/*`、`proof*`、`verification*`、`fixed/*`、`duty/*`）。

## 建议修复顺序

1. **先补 P0 #10（rules）+ #8（未取货/待客服确认禁止导航）+ #13/#14/#15（起点、自动存 trip、排序来源）**：改动小，直接避免"服务端不知道、错误放行"。
2. **P0 #1–#7（完整导航会话：preflight/route/progress/session/action + 语音 + 到站通知 + 客户位置 + 交通）**：这是原生导航重写的核心工作量，建议单独立一个版本（2.3.0）。
3. **P1 #11（Code39）、#12（定位跟随服务端规则）、#17/#18（扫码/新单提醒细节）、#25/#26（退出页签、统计口径）**。
4. **P2 文案/主题（#27/#28）**：可顺手做，不影响流程。
