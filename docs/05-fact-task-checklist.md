# 原生 iOS 脚夫端 事实任务清单（执行台账）

- 来源：`docs/04-native-vs-web-gap-checklist.md`（2026-12-30，40 项）
- 目标：逐项落地到 `BrisCourierNative`（KMP `shared` + SwiftUI `iosApp`），并出未签名 IPA 包。
- 状态标记：`[ ]` 待办 / `[~]` 部分完成（附说明） / `[x]` 完成（附证据）
- 交付版本：**2.2.0**（build 2）——未签名 IPA：`artifacts/BrisCourierNative/2.2.0/BrisCourier-unsigned.ipa`（2,005,418 字节）
- CI：GitHub Actions run `52718591499`（commit `ced6a59`）全绿；本地 `:shared:testDebugUnitTest` 通过

## 批次 1：登录 / 身份 / 等待审核（A1–A4、A10 为 P0）

- [x] A1 固定脚夫登录成功后直接进入主界面（不再选花名）——`AppModel.doFixedLogin` 成功后 `enterMain()`；`fixedSession().isAuthenticated` 也直接进主界面
- [x] A2 登录页默认"流动脚夫·选花名"，进入即展示花名卡片；固定账号为另一 tab——`LoginView`（`loginTab = .flow`，`.task` 自动 `loadSlots`）
- [x] A3 选花名自拍弹窗（前置相机+相册+预览+重拍+压缩 jpeg）并带 `photo_data` 提交；等待页回显自拍——`SelfieSheet.swift` + `FrontCameraPicker`；`confirmSelfie` 用 `ImageUtil.dataUrl(1280, 0.7)`；`PendingView` 通过 `verification-photo` 回显
- [x] A4 按 `verificationRequired/selfieEnabled` 分流 + 三种 roleNote 文案 + 配置失败提示——`AppModel.roleNote` / `beginRole` / `loadVerificationConfig` / `retryLoadConfig`
- [x] A10 等待审核页：自拍/剩余秒数/拒绝过期自动回退并给原因；按钮"返回重选/刷新状态"——`PendingView`（倒计时 TimelineView、刷新/返回重选）+ `checkPendingOnce`（approved/expired/rejected/未找到分别处理）

## 批次 2：登录/会话细节（A5–A9、A11–A13）

- [x] A5 核实流动脚夫身份方式：网页生产环境 `BRIS_ANON_SESSION=true`，花名卡片直接用匿名会话；原生 device_token 等价（已更新 docs/04 口径，不实现邮箱 OTP）；固定账号页补"忘记密码联系管理员"说明
- [x] A6 固定登录请求体对齐 `{account,email,password,deviceToken,deviceLabel}`，去掉"记住登录"开关——`shared.fixedLogin` + `doFixedLogin`
- [x] A7 固定账号 7 种 code 文案映射并留在固定账号 tab——`AppModel.fixedSessionMessage` / `handleSessionEnded` / `doFixedLogin`
- [x] A8 记住上次固定账号并回填——`rememberAccount` / `rememberedAccount`（UserDefaults `bris_last_account`）
- [x] A9 花名占用 10s 轮询 + 占用细分文案 + 本机占用"点击继续"——`startSlotsPolling`（10s）、`occupiedMessage`、`RiderSlot.isMine/occupiedBy/remainingSeconds`
- [x] A11 会话/花名结束 401 code 细分文案 + flow 模式 `identity/reset`——`riderSessionMessage` + `handleSessionEnded`（flow 调用 `client.resetIdentity()` 后重拉配置与花名）
- [x] A12 任务全部完成弹"是否退出登录？否，保留登录 / 是，退出登录"——`applyBundle` 检测 `taskState.hasOpen` true→false；`RootView` alert 调用 `keepLoginAfterDone` / `logoutAfterDone`
- [x] A13 心跳/刷新严格按服务端秒数；切回前台立即刷新+心跳+重拉花名——`startMainLoop` 使用 `sessionPolicy.heartbeatSeconds/refreshSeconds`；`onAppActive` 刷新+心跳+`checkPendingOnce`/`loadSlots`

## 批次 3：包裹模型与任务页（B1–B12）

- [x] B1 以服务端 `packages` 为调度单位：整包取货/整包签收/整包暂缓；次日单 isFuture 保护、历史单 isHistoric 区分——`ServerModels.SBundle/SPackage/STaskCard` + `TasksView` 按包裹卡片
- [x] B2 包裹卡片：包裹号/合并 N 单/客户/地址/电话/现金汇总/波次/承诺/日期/照片状态/时间线/暂缓/重派/复制地址/导航——`TasksView.TaskCardRow`
- [x] B3 顶栏品牌+代号+同步状态+语言+刷新；duty 横幅；KPI 待配送/已取货；"待补照片 N 包"chip 与筛选——`TasksView.topBar/kpiRow/filterBar`
- [x] B4 下线 409 blockers 清单弹窗（含去补传照片）；暂停态"已暂停"——`toggleDuty` 解析 `blockers`；`DutyBlockView`；`DutyCard`
- [x] B5 单包取货确认、勾选批量取货(`pickup-batch`)、一键取货——`TaskCardRow/onPickupTap/pickupBatch/pickupAll` + 确认 alert
- [x] B6 扫码：连续扫多包计数、语音播报+试听、手电筒、手动输入 PK/SO、自助接单(selfClaim)文案——`ScanView.swift`（AVFoundation + AVSpeechSynthesizer）
- [x] B7 送达：整包一次确认、包摘要/现金汇总、交付场景必选（面对面交付/放门口/放邮箱/其他位置）、普通单照片可后补、现金单交货照+现金照必传、失败进本地补传队列——`DeliverSheet.swift` + `AppModel.deliverCard/addProofs/proofQueue`
- [x] B8 未送达：`package/undelivered` 整包原子暂缓、可选现场照(`proof` kind=attempt)、带定位、文案/按钮对齐——`UndeliverSheet.swift` + `AppModel.undeliverCard`（失败入本地队列）
- [x] B9 已到达：整包到达 + 携带定位——`arriveCard/arrive`（`order/arrived` 带 lat/lng/accuracy）
- [x] B10 币种按 `config.defaultCurrency`/订单币种格式化——`Money.fmt` + `model.fmtMoney`
- [x] B11 凭证查看（proof-image）+ 补传模式（不改状态、可补现金照）——`ProofSheet`、`ProofThumbView`、`model.addProofs(proof-batch)`
- [x] B12 bundle 关键字段缺失校验（config/currency/packages/proofState）——`SBundle` 宽容解析 + 缺省兜底（defaultCurrency=AUD、packages 空、proofState 默认值）；`DutyBlockView` 校验保护

## 批次 4：我的 / 通知 / 辅助（C1–C5、D1–D10）

- [x] C1 底部 4 Tab：任务/路线/导航/我的——`MainTabView`
- [x] C2 路线页：波次 chips、本趟勾选、服务端 route/plan、按包裹站点列表、拖动调序同步 task-order、单站到达/导航、暂缓待处理列表——`RouteView.swift`（上移/下移并 `saveTaskOrder`）
- [x] C3 导航页：地图+站点路线+当前站卡片+外部地图跳转(Apple/Google)+重新规划+到达/送达/暂缓+退出——`NavView.swift`（MapKit 标注）
- [x] C4 定位：CoreLocation 采集、后台定位模式、`location/track` 批量上报+本地缓冲重试、我的页位置共享开关、送达/未送达/到达带定位——`LocationTracker.swift` + `AppModel.handleLocationPoint/flushLocation/setLocationSharing` + Info.plist 定位权限/`UIBackgroundModes=location`
- [x] C5 外部地图（Google Maps / Apple Maps 跳转）——`Components.openAppleMaps/openGoogleMaps`
- [x] D1 我的页重构：上线/下线卡、我的信息、家庭地址、界面样式、身份核实、位置共享、新订单提醒、WhatsApp 通知、到货通话录音、退出登录、切换站点——`MeView.swift`
- [x] D2 新订单提醒：系统通知授权+新订单本地通知+响铃/振动+测试铃声——`NotificationManager.swift` + `MeView.notifyCard` + `applyBundle` 新单检测
- [x] D3 家庭地址：地址搜索(geo/search)、解析(geo/resolve)、定位反查(geo/reverse)、保存/清除(home)；路线结束询问是否回家——`HomePickerView.swift` + `AppModel.geo*/saveHome/clearHome` + `RouteView.homePromptCard`
- [x] D4 WhatsApp 通知绑定：状态查询、手机号生成绑定码、打开 wa.me、刷新状态——`WhatsAppView.swift`
- [x] D5 到货通话录音列表 + 播放——`ArrivalRecListView.swift`（AVAudioPlayer）
- [x] D6 多语言 简/繁/EN 切换——`I18n.swift`（`AppLang`/`tr`）+ `MeView`/`LoginView` 入口
- [x] D7 3 套主题（深色经典/BRIS 品牌/清新浅色）切换并记忆——`Palette.swift` + `AppModel.setTheme` + UserDefaults
- [x] D8 测试模式悬浮球（testMode）+ 测试数据提示——`MainTabView` TEST 悬浮球 + alert
- [x] D9 隐藏调试信息（设备标识/Cookie 字节/站点 URL）——用户可见页面不展示 deviceToken/cookie/URL（我的页仅显示版本与站点名称）
- [x] D10 登录页品牌头与主题/语言快捷入口——`LoginView.header`

## 批次 5：出包与核对

- [x] E1 更新 `docs/04` 中 A5/A6 口径（与核实后的网页行为一致）
- [x] E2 本地 `:shared:testDebugUnitTest` 通过（BUILD SUCCESSFUL）
- [x] E3 推 GitHub 触发 iOS CI，修复至全绿——run `52718591499` 全绿（首轮 run `52717903664` 暴露 4 个编译错误已修）
- [x] E4 下载未签名 IPA 到 `artifacts/BrisCourierNative/2.2.0/BrisCourier-unsigned.ipa`
- [x] E5 逐项回填本台账并汇报

## 说明与后续

- 核对方式：代码逐项对照 + shared 单测 + macOS CI 编译/归档通过；**尚未在真机上做交互回归**，真机安装后建议按上文 A/B/C/D 顺序点一遍。
- 已知取舍：网页的推送/轮询类细节（如导航中的实时转向播报、服务端 OSRM 路形绘制）在原生端以「服务端路线顺序 + 站点列表 + 外部地图跳转」实现，未复刻网页的全部 turn-by-turn。
