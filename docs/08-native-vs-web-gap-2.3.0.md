# 原生 iOS 2.3.0 vs 脚夫端网页 3.5.9 页面行为差异核查清单

> 核对基准
> - 原生：`BrisCourierNative` 2.3.0（commit `db59ad1`，`iosApp/Sources/*.swift` + `shared/CourierClient.kt`）
> - 网页：`Happin.Depoter/.../wwwroot/courier/app.html` 3.5.9（最新提交 `d9308fd`）
> - 核查方式：逐页读 Swift 源码，与 app.html 对应函数/渲染片段逐项比对（只看行为，不含纯视觉样式）
> - 结论：登录/核验/扫码/取货/送达主流程已可用；差距集中在 **①登录自助激活/改密 ②任务页信息与快捷入口 ③路线页预览与排序 ④导航页高级引导（车道/录音/离站/选项） ⑤凭证与后台定位细节**。

---

## 一、P0（功能缺失或与网页行为相反，影响日常使用）

| ID | 页面 | 网页 3.5.9 行为 | 原生 2.3.0 现状 | 代码依据 |
|---|---|---|---|---|
| P0-01 | 登录页（固定账号） | 提供「首次激活」（邮箱验证码设密码）与「忘记密码」（邮箱验证码重置密码并登录），`brisAuth.sendOtp/verifyOtp/resetPasswordForEmail` | 无激活/重置入口，只有一句“忘记密码请联系管理员重置”；KMP 层也无 OTP 接口 | `LoginView.fixedSection`；`shared/CourierClient.kt` 无 verifyOtp/sendOtp/resetPassword |
| P0-02 | 路线页 | 本趟有未取货包裹时**允许预览路线**，提示“可预览路线，取货后才能点击「开始导航」”，只禁“开始导航” | `previewPlan()` 遇到 `unpickedSelected` 直接报错返回，不允许预览（与网页相反） | `RouteView.previewPlan()` L465-475；web app.html L4763-4764 |
| P0-03 | 任务页/路线页 | 每张卡片有「导航 / 回程派送 / 等待客服确认」按钮（`navOne(id)`），可对单个包裹直接开始导航（回程单显示“回程派送”） | 全项目无 `navOne` 等价入口；只能到路线页勾选后整批开始 | `TasksView.actionRow`、`RouteView.routeCard`；grep 无单包导航 |
| P0-04 | 导航页 | 先进入**预览态**（地图折线+站点列表+开始按钮），确认后才创建导航会话 | 路线页点“开始导航”即 `nav.start()`：preflight→route→session→开始上报，无预览确认；Nav 页空闲仅提示去路线页 | `RouteView.startNav()`；`NavEngine.start()`；web `navPreviewCard/navStartBtn` |
| P0-05 | 凭证补传弹窗 | 3.5.8 起待签收单号取 `proofState.pendingOrderNos`（缺失回退 `deliverTargetNos`），仅用于展示待交付订单号；`openProof` 找不到订单会 toast“订单数据已更新，正在刷新，请稍后重试”并 loadAll 重试 | `SPackage.pendingOrderNos` 读的是顶层 `p["pendingOrderNos"]`（读错层级），且未回退 `deliverTargetNos`；该字段也未在任何弹窗使用；无 openProof 重载重试 | `ServerModels.swift` L414-429；`DeliverSheet.swift` |
| P0-06 | 我的-位置共享 | 网页按 owner+rider 隔离离线缓冲；切后台/回前台有 flush 处理 | ①Me 页文案写“切到后台时继续按定位变化上报”，但主循环/`locationTick` 全部 `appActive` 门控，切后台即停止采样与上报（`location/track` 不发送），文案与实现不一致；②定位缓冲/开关的本地 key 只用 `riderName`，未带 owner/站点隔离 | `AppModel.swift` L874/1373-1392/1467；`MeView.locationCard` L132；`LocationTracker.swift` |
| P0-07 | 导航-到站通知 | 到站通知卡片提供快捷「打电话 / 发短信」和到站通话**录音/上传**（ulaw 回放），录音可在我的-到货录音回放 | 仅显示到站通知状态文字，无 call/sms 动作、无录音上传；我的页录音列表只能播放网页/其他端上传的录音 | `NavView.statusRow` L250；web `navNoticeStack`、录音函数 |
| P0-08 | 导航-离开站点 | 离开当前站弹 `navLeaveBar`（返回/跳过，采集离站原因并继续后续站） | 无离站检测/提示条，仅“下一步/暂缓/重新规划”按钮 | `NavView`；web `navLeaveBar/navLeaveBackBtn/navLeaveSkipBtn` |

---

## 二、P1（体验/信息差明显，建议本轮或下轮修）

### 任务页（TasksView）

| ID | 差异 |
|---|---|
| P1-01 | 缺网页顶部 4 条全局提示：`tierLine`（本趟 N 包/单、盈亏平衡目标、层级、含往返时长目标）、`histLine`（历史单 N）、`futureLine`（未来单 N）、`priLine`（优先配送 N 单置顶） |
| P1-02 | 导航中缺 `navLegend`（已送达/待送达图例）与卡片上的已送达/待送达角标（`navBadge/navCls`） |
| P1-03 | 波次分隔条：网页用服务端 `waveBuckets` 语义（当前配送/待取货/打包中 + `wave-label · N 包`，同步中显示“波次信息同步中，请刷新”）；原生用前端按卡片状态推断 `waveGroupState` |
| P1-04 | 波次 chip 缺网页的“未取货 N 包”等状态/计数文案（原生 chip 只有波次名+粗状态，Route 页同） |
| P1-05 | 卡片动作：缺「导航 / 回程派送 / 等待客服确认」按钮；缺 web 的“地图”统一入口和“复制”（web copyNav 复制导航文本）；原生多了「到达」「暂缓」按钮（网页任务卡无） |
| P1-06 | 卡片信息：缺“承诺送达”行、待回程原因行（含“客服已确认可回程/等待客服确认”）、打包中提示条（“厨师已分配…打包完成后才开放取货”）、收款行（“💵 需收现金 / 已在线支付”）、凭证缩略图列（点击放大）；缺“同客合包 N 单”badge 与“照片已上传”badge |
| P1-07 | Tier 徽标直接显示 `"Tier " + rep.tier`，未走网页 `serviceTier()/tierLabel()` 映射；状态 Pill 文案来源不同（网页 allDone→已送达/anyOut→配送中/anyAssigned→待取货/否则打包中） |
| P1-08 | 批量栏/空态/测试模式：①`batchBar` 在无待取货时整条隐藏，测试模式“一键全部取货”按钮随之消失且没有“暂无待取货”禁用态；②空态扫码按钮只在 `todo/all` 且非照片筛选显示，网页 `selfClaim` 空态也显示“扫码接单”；③一键取货候选：网页要求 `cfg.testMode` 且 `status==='assigned'` 且排除任何 `packing`；原生用 `isPendingPickup`（`canPickup` 或 assigned/packing）且判断 `bundle.isTestMode || model.testMode` |
| P1-09 | “加入本趟配送”行显示条件：网页仅 `inSelWave && (anyAssigned||anyOut) && !future`；原生按“非次日/非历史/非待取货/非全部完成”显示（不在当前选中波次也会显示） |
| P1-10 | 任务筛选：原生多出 待办/全部/照片等自定义 Tab 与筛选逻辑，网页为波次 chip+“待补照片”筛选，两者筛选项和“已送达/历史单”收纳口径不同 |

### 扫码页（ScanView）

| ID | 差异 |
|---|---|
| P1-11 | 3.5.9 文案：手动输入框 placeholder 仍写“PK/SO”，缺 ORD；网页 `applyScanLang` 按接单/取货动态更新 placeholder/hint |
| P1-12 | 成功结果展示：网页解析 `scannedOrderNo`、`packageNo`、`orderNos`、`pickedCount`、`claimed`，展示“订单 X → 包裹 Y”“取货成功（N 单）/ 接单成功（N 单）”；原生只用 `orderNo/packageNo/message`，不展示订单数 |
| P1-13 | 语音播报：网页播报“订单 X 所属包裹 Y，取货成功，共 N 单，本次已扫 M 包”；原生只播报消息文本，无订单/包裹/已扫计数 |
| P1-14 | 重复扫码文案：网页接单模式“该包裹已接单取货，无需重复扫码”，取货“该包裹已取货，无需重复扫码”；原生统一“已取货，无需重复扫码” |
| P1-15 | 失败提示：网页附带状态条（“⚠ 未完成接单/取货，请查看上方提示”）；原生无状态条，只有结果卡+系统音/震动 |

### 凭证/补传弹窗（DeliverSheet / ProofSheet）

| ID | 差异 |
|---|---|
| P1-16 | 网页 3.5.7+ 在弹窗内有 `#proofError` 行内错误框，未选交付场景时滚动定位到 handover 区；原生仅顶部 Banner，不滚动 |
| P1-17 | 保存失败：网页 `setProofError + toast + loadAll()` 自动刷新数据；原生只显示错误字符串，不刷新 |
| P1-18 | 401：网页走 `onCourierNotVerified` 并提示“登录状态已失效，请重新登录”；原生由 `handleCommon` 统一处理，提示按服务端 message 透传，未做该专门文案/流程核对 |
| P1-19 | 补传成功：网页清空、关闭弹窗并 toast“已补传 N 张照片”；原生返回“凭证已补传”，文案不含张数，关闭逻辑未统一 |
| P1-20 | 网页 `saveProofBtn` 有 `dataset.busy` 防连点与 `proofSaveButtonText` try/catch 回退；原生用 `submitting` 同步防连点（等价），但无 `proofPkgInfo` 校验/异常回退 |
| P1-21 | 网页 Proof 弹窗按 `proofState` 判断可补传/待交付；原生直接信 `SPackage` 汇总字段（见 P0-05） |

### 路线页（RouteView）

| ID | 差异 |
|---|---|
| P1-22 | 排序：网页支持拖拽（`routeDrag*` 指针事件）排序；原生仅上移/下移按钮（手动模式与自动保存逻辑一致） |
| P1-23 | 预览调用：网页走 `optimizeRouteServer`/`routePlanKey` 缓存与服务端优化；原生每次直接 `nav/route taskPreview`，无缓存/键控 |
| P1-24 | 锁单视图（导航中）：网页保留送达/到访不遇站点原位并显示锁定说明；原生 `lockedSection` 展示 `nav.stops` 简化列表（已到达/暂缓/当前站标记），状态枚举与展示丰富度不同 |
| P1-25 | 网页路线卡片含每站「导航/到达(视状态)/地图」按钮；原生路线卡片无操作按钮（仅勾选+上下移） |
| P1-26 | 起始默认勾选与网页 `routeInitSel` 规则只做了“trip 优先、否则非次日全选”，网页还考虑 inSelWave/已送达等条件（需按真实数据回归比对一次） |

### 导航页（NavView / NavEngine）

| ID | 差异 |
|---|---|
| P1-27 | 缺车道级引导（`navLaneGuide/navLaneArrows`、`navExtractLaneSets`） |
| P1-28 | 缺静音/精简播报/语音偏好设置（`navMuteBtn/navConcise/navSpeechVoicePref`）；原生语音开关只在扫码页有 |
| P1-29 | 缺路由选项：避开高速/避开收费/避开拥堵重新规划（原生只有“避开拥堵重算”，`nav/route` 里 `alternatives=false`） |
| P1-30 | 缺交通事件卡片：网页展示标题/描述/来源/详情/单条避开/关闭；原生只显示“附近 N 个，其中 M 个在路线”+ 一键避开拥堵 |
| P1-31 | 缺航点分组/多点上下客（`navWpPanel/navWpTitle`、`nav/group-stops`）；原生无相关接口与 UI |
| P1-32 | 缺转向步骤列表（`navStepsPanel/navStepsList`）与手动到达按钮（`navManualArriveBtn`；原生当前站已有“到达”按钮，位置不同） |
| P1-33 | 缺地图控制：缩放按钮/回正/指南针（`navZoomCol/navCenterBtn/navCompassBtn`）、定位授权引导框（`navLocPrompt`）；原生仅跟随/车头朝上/全屏/步行开关 |
| P1-34 | 缺外部地图跳转按钮（`navExternalBtn`）；原生在停靠面板提供 Google/Apple 地图打开（能力有，入口位置不同） |
| P1-35 | 导航前拦截弹窗：网页 `navBlockedModal`/`navPickupBlockedModal` 列出被拦站点；原生在路线页以一行错误 Banner 提示，无逐站列表 |
| P1-36 | 到站通知：网页 `navNoticeStack` 可堆叠多条通知并操作；原生仅单条 `arrivalInfo` |
| P1-37 | 网页导航具备离线瓦片缓存/MapLibre/预测平滑/路线恢复/速度语音/英语读法/调试 HUD；原生为 MapKit/自绘路线 + 简化语音与偏航重算（平台/实现差距，按需补） |

### 我的页（MeView）

| ID | 差异 |
|---|---|
| P1-38 | 缺登录账号邮箱行（网页 `meEmail = rider 邮箱`，含清洗）；原生只显示“代号/账号/类型” |
| P1-39 | 统计口径：网页“今日完成”= 全部 delivered/completed 订单数，“签收照片”=`proofs.filter(rider===当前rider).length`；原生拆成 6 行（已完成订单数/签收凭证数/今日完成/今日签收照片/待补照片包裹/待同步队列），其中签收凭证数是 finished 单 delivery+cash 数求和，与网页 proofs 行数口径不同 |
| P1-40 | 家庭地址选择：网页有地图选点+拖动图钉微调+“确认后才保存”；原生只有地址搜索+当前位置反查+手动填写，无地图/图钉微调（有清除/修改/保存） |
| P1-41 | 测试模式悬浮球：网页点击切换状态 pill；原生点击弹出静态说明 Alert |

### 定位/同步/通知

| ID | 差异 |
|---|---|
| P1-42 | 主循环（心跳/刷新/导航 tick/凭证与暂缓队列/定位上报）全部 `appActive` 门控：切后台全停，回前台再补；网页在页面可见时才跑，但恢复时机/离线队列落盘策略不同；原生凭证/暂缓队列落盘，定位缓冲落盘 key 未带 owner/site |
| P1-43 | 新订单提醒：原生仅前台轮询→本地通知+横幅；网页为页面内 Notification/响铃/标题闪烁；两者都无服务端 APNs 推送（杀进程/后台收不到），如需后台到达需接 APNs（平台限制） |

---

## 三、P2（细节/文案/低成本差异）

| ID | 差异 |
|---|---|
| P2-01 | `ServerModels` `packageNo` 未 trim（网页 3.5.9 `mapOrderRows/pkgKeyOf/courierPkgKeyOf` 已 trim），含空格数据会导致包裹分组/匹配不一致 |
| P2-02 | 网页 `proofPkgInfo` 缺 proofState 时回退 `deliverTargetNos`；原生不做回退 |
| P2-03 | 网页扫码手动输入空值提示“请输入包裹号”；原生空值直接忽略无提示 |
| P2-04 | 网页有首次激活/忘记密码的登录消息/错误码映射 `authErr`；原生固定登录错误只透传 message |
| P2-05 | 网页固定账号登录页有“记住账号/邮箱”回填；原生 `account` 持久化逻辑未与网页逐字段核对 |
| P2-06 | 网页顶部/导航调试 HUD、车道调试入口、速度语音读法开关等调试能力原生未实现（非业务必须） |
| P2-07 | 网页 `IsFixed` 流动脚夫匿名展示/账号为空处理与原生“流动脚夫”占位展示文案不同 |
| P2-08 | 原生 Me 页“位置共享”说明文案声称后台继续上报（与 P0-06 实现不符，修实现或改文案） |
| P2-09 | 原生任务卡“到达/暂缓”按钮为网页没有的额外操作（确认是否保留） |
| P2-10 | 网页 `openProof`/`saveProof` 的 401 重登、`onCourierNotVerified` 与原生 `handleCommon` 的跳转阶段（Pending/Login）提示文案不完全一致 |

---

## 四、本轮确认已对齐（无需再改）

- 固定账号登录直接进入任务页；流动脚夫登录即见花名（不先输账号），选花名后自拍核实（2.2/2.3 已修）
- 扫码页：手电筒、QR+Code39、扫码取货/自助接单标题切换、重复 2 秒防抖、振动/蜂鸣、`package/pickup` 服务端兼容 ORD/SO（服务端侧已支持，客户端仍透传）
- 任务页：KPI（待配送/已取货/待补照片包）、波次 chips、勾选批量取货/全选、测试模式一键取货（条件见 P1-08）、凭证缺失提示条+立即补传、送达确认弹窗（交付照/现金照/仅保存照片/暂缓/包内订单折叠）、PRIMARY 按钮文案、`proof-batch` 队列
- 路线页：导航中锁单、trip 自动保存（150ms 防抖）、手动排序/恢复默认、未取货/待客服确认拦截、预览/开始导航、回家站点
- 导航：`nav/preflight/route/progress/sync/session/action`、偏航重算、语音转向播报、到站通知（仅提示）、客户位置轮询、交通事件标注、步行模式/车头朝上/跟随/全屏、暂缓/恢复/回家/到达/送达/未送达
- 我的页：值班卡、位置共享开关（服务端规则联动）、通知开关/测试铃声、家庭地址搜索保存清除、主题 classic/bris/fresh、三语、重置身份、退出登录（固定回固定 tab/流动回花名）、切站、WhatsApp、到货录音列表播放
- 登录/等待授权/URL 受控/站点选择/核验自拍：2.2→2.3 已对齐，本轮未发现 3.5.9 引入的新差异

---

## 五、建议修复顺序

1. **P0-01** 登录激活/忘记密码（不补则新固定脚夫无法登录）
2. **P0-02 / P0-03 / P0-04 / P0-05** 路线预览放开、单包导航入口、导航预览态、凭证弹窗数据层级+重载
3. **P0-06 / P0-07 / P0-08** 定位后台实现与文案一致、到站通知动作与录音、离站提示
4. **P1-01~P1-10** 任务页信息/按钮/批量与测试逻辑对齐
5. **P1-11~P1-21** 扫码 3.5.9 口径 + 凭证弹窗交互
6. **P1-22~P1-37** 路线/导航增强（拖拽、车道、静音、选项、交通卡、航点组）
7. **P1-38~P1-43 + P2** 我的页口径、家庭地址地图、trim/文案等收尾
