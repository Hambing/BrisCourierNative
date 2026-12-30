# BRIS 脚夫端 页面流与功能清单（阶段 0）

> 依据：`Courier` 模块 `wwwroot/courier/app.html`（与 `courier.html` 同哈希同步，3.5.6，760,515 字符 / 13,864 行 / 788 个 JS 函数 / 约 189 组三语词条 / 两套主题 bris·classic）与 `BrisRoutes.cs` 路由表。
> 目的：把 H5 的页面与交互翻译成原生页面清单，并明确每个页面依赖哪些接口与原生能力。

## 1. 现有 H5 顶层结构

- **`loginView`（登录/身份）**：`loginModeTabs` 两个模式——「花名（流动脚夫）」与「固定账号（账号+密码）」；`riderSelectView` 花名选择（`rider-availability` 展示占用）、`selfiePreview` 自拍预览、等待审核页（轮询 `verification` 状态）。
- **`appView`（主应用，4 个底部 Tab，对应 `data-page`）**：
  - **`tasks` 任务**：订单/包裹任务卡、波次筛选、批量取货、凭证缩略/预览（`proofPreview`）、未送达弹层（`undeliverPhotoPreview`）。
  - **`route` 路线**：路线优化（`route/plan`）、拖拽排序（`task-order`）、锁定路线（`renderLockedRoute`）。
  - **`nav` 导航**：预览卡（`navPreviewCard`）、导航地图、转向引导（`navStepsPanel`）、途经点面板（`navWpPanel` / `navSheet`）、到达/离站/暂缓处理、客户实时位置、交通事件卡。
  - **`me` 我的**：个人/花名/固定账号信息、值班上线/下线（`renderDutyUI`、`showDutyBlockModal`）、WhatsApp 绑定（`renderWhatsApp`）、家庭地址（`renderHomeCard`、`openHomePicker`）、主题切换（`themeSheet`）、语言、退出/切换身份。
- **其他浮层**：扫码弹层（`openScanModal`，H5 用 zxing；App 走原生 `ScanActivity`）、相机（原生 `CaptureActivity`）、主题面板、根菜单（Android 备份键 `showRootMenu`）。

## 2. 关键业务流程（原生页面顺序）

### 2.1 启动与网关授权门（App 特有，必须在最前）

1. 原生启动页（品牌/版本/站点）→ 选择站点（`bris.one2free.top` / `bris.happin.me` / `bris.ciggyrepublic01.com`，沿用现有 `BrisCourierApp/www/index.html` 的站点与主题选择，主题 `bris`/`classic`）。
2. 读取本地持久 Cookie；向目标站点发首个探测请求（带 `UA: ... BRIS-CourierApp/<ver>`）：
   - 200/正常 JSON → 进入 2.2；
   - 响应头 `X-Depoter-Guard: user_access`（或 403 HTML 挑战页 / JSON `code=user_access_pending`）→ 进入**原生等待授权页**（流程见 `03-native-integration-checks.md` 第 2 节）：完成挑战→注册访客→上报司机标签（后台显示“司机：xxx”）→每 4s 轮询状态→放行后持久 `__depoter_ua_pass` Cookie → 自动进入应用。
   - 网关 URL 受控撤销/过期 → 任何接口收到 `X-Depoter-Guard: user_access` 都回到等待授权页，不清除脚夫会话 Cookie。

### 2.2 登录与身份核验

| 流程 | 步骤 | 接口 |
|---|---|---|
| 启动校验 | 读 `fixed/session` 判断固定脚夫是否仍有效；否则看 `bundle`（或 `verification`）返回 401 的 code 分流 | `GET fixed/session`、`GET bundle` |
| 固定账号登录 | 账号+密码表单 → 登录 → 保存 Cookie（400 天传输凭证）→ 拉 `bundle`；显示剩余保留时长（`fixedRetentionHours`） | `POST fixed/login` → `GET bundle` |
| 花名（流动）登录 | ① 选花名页（`rider-availability` 显示占用/到期）② 读 `verification-config`（是否需核验/是否需自拍/并发规则）③ 可选自拍（原生相机；≤1600px JPEG 82 base64）④ 提交 `verification` ⑤ 等待审核页：展示刚拍照片（`verification-photo`）、轮询 `verification` 直到 `approved` 或 `expired`/被拒 ⑥ 成功后自动进主应用（Cookie 已下发） | `GET rider-availability`、`GET verification-config`、`POST verification`、`GET verification`、`GET verification-photo` |
| 退出/换人 | 我的 → 退出：确认后调 `logout`（或 `identity/reset`）→ 清本地状态回登录页 | `POST logout` / `POST identity/reset` |

### 2.3 任务（tasks）

- 进入/下拉刷新/周期刷新：`GET bundle`（按 `sessionPolicy.refreshSeconds` 轮询；前台 15–30s，后台由守护服务按新单轮询频率拉取）。
- 任务卡：`taskView.orderedOrderNos` 顺序渲染；每单状态/金额/现金标记/`flags`/`customerNote`/`packageCash`/`proofStatus` 全部来自 `bundle`，原生只渲染。
- 操作：
  - 取货（单包/整包/批量）：`order/pickup`、`order/pickup-batch`；扫码取货/接单：`package/pickup`（扫码内容兼容包裹号与 SO 订单号，原生 MLKit 扫 Code39/QR）。
  - 妥投：拍摄/选择凭证 → （可选）压缩 → `order/deliver-package`（整包+凭证一次事务）；兼容旧单 `order/deliver`；凭证补传 `proof` / `proof-batch`，查看 `proof-image`。
  - 未送达/暂缓：原因选择 + 备注 + 可选照片 → `order/undelivered` / `package/undelivered`（带 `clientAttemptId` 幂等键，弱网进离线队列重放）。
  - 已到站上报：`order/arrived`。

### 2.4 路线（route）

1. 选择订单/波次 → `route/plan`（服务端优化顺序）→ 展示建议路线。
2. 拖拽调整顺序 → `task-order` POST 持久化（GET 恢复，跨设备一致）。
3. 锁定路线（`renderLockedRoute`）→ 进入导航。

### 2.5 导航（nav）——原生工作量最大、最需先定义边界

1. 进入前 `nav/preflight` 预检（返回阻塞项则提示）。
2. `nav/route` 取路线（Mapbox 主 / OSRM / Valhalla 兜底，服务端算路）；恢复时 `GET nav/session` 或 `GET trip`。
3. 导航循环（前台 + 后台前台服务）：
   - 定位采集（融合定位/速度/航向）→ `location/track` 批量上报；
   - `nav/progress` 上报定位，服务端裁决稳定到站/离站超时自动暂缓；
   - 状态同步 `nav/sync`、会话持久化 `POST nav/session`；
   - 站点操作 `nav/action`：`hold` / `release_hold` / `select_stop` / `manual_arrive` / `reorder` / `append_home`（加家庭地址为最后一站）；
   - 途经点分组 `nav/group-stops`（同地址 80m / 距离 40m 阈值服务端算）。
4. 到站通知（`arrival-notice`）：`evaluate` → 服务端建/复用会话 → `sync` 获播报动作与消失时间 → 播报（TTS + 提示音）→ 客户接听状态回显；`list` 增量拉取；录音回听 `GET arrival-notice/{id}/recording`（音频流）。
5. 客户位置：`customer-locations?orderNos=` 轮询（原生前台服务/导航页定时 5–10s），单订单 `order/customer-location`。
6. 交通：`traffic/events` 定时刷新；`traffic/plan` 做避开/评分/重算；偏航或用户点重算 → 客户端重新 `nav/route`。
7. 语音播报：原生 TTS（替代 `TtsEngine`/`speechSynthesis`）：转向提示、距离提示、到站/离站、新单提醒、中文/繁中/英文（en-AU）三语。
8. 导航退出/结束：`nav/session {active:false}`。

### 2.6 我的（me）

- 个人资料与花名/固定账号信息：来自 `bundle`（`rider`/`fixed`/`verification`/`fixedRetentionHours`）。
- 值班：`GET duty` 显示状态与阻塞项；`duty/on` 上线；`duty/off` 有阻塞项时弹窗列出 `blockers[]`。
- 家庭地址：`GET/POST/DELETE home` + `geo/search|resolve|reverse` 联想/解析/反查。
- WhatsApp：`GET whatsapp/status` 展示；`POST whatsapp/bind {phone}` 绑定，处理 409 `PHONE_IN_USE`/`CHANNEL_LOCKED` 提示。
- 主题（bris/classic）与语言（简中/繁中/英文）：本地设置（DataStore/UserDefaults）。
- 检查更新/安装上报：沿用 BrisApp 安装页与首次启动匿名上报（原生 HTTP 上报，不走 WebView）。
- 退出登录 / 重置身份：`logout` / `identity/reset`。

### 2.7 后台与离线能力（现有 App 已有，原生平迁）

| 能力 | 现状（壳内） | 原生实现 |
|---|---|---|
| 后台心跳/花名续租 | `CourierGuardService` 轮询心跳 | 前台服务 + WorkManager 定时 `session/heartbeat`（服务端 3h 租约、心跳阈值 `sessionPolicy.heartbeatSeconds`） |
| 新单轮询通知 | 前台服务 `dataSync` 轮询 | 前台服务轮询 `bundle` + 本地通知（可后续接 FCM） |
| 驾驶模式定位续传 | `location` 前台服务 + 队列 | 前台服务 `location` + 原生融合定位 + 离线队列 |
| 离线队列 | `OfflineQueue`（SQLite，native 桥接） | Room/SQLite + WorkManager 重放（带 `clientAttemptId`） |
| 扫码 | `ScanActivity`（CameraX+MLKit，手电筒） | 沿用/重写为 Compose 页面 |
| 拍照 | `CaptureActivity`（前/后摄，1600px/JPEG82） | CameraX/AVFoundation |
| 语音 | `TtsEngine` 接管 `speechSynthesis` | 系统 TTS + 音频焦点 |
| 相机/扫码兜底 | H5 `zxing` 库 | 不需要 |

## 3. H5 → 原生页面映射（Phase 1 MVP 拆分建议）

| 原生页面（Android Compose / iOS SwiftUI） | 对应 H5 | 接口 | MVP 阶段 |
|---|---|---|---|
| Splash / 站点选择 | `www/index.html` | — | P1 |
| 授权等待页 | 网关 `url-access-courier.html` | 网关握手 4 接口 | P1 |
| 登录页（双模式 Tab） | `loginView` + `loginModeTabs` | `fixed/session`、`fixed/login`、`verification-config`、`rider-availability` | P1 |
| 花名核验/自拍/等待审核 | `riderSelectView`、`selfiePreview`、等待页 | `verification`、`verification-photo` | P1 |
| 任务页 | `tasks` | `bundle`、`order/pickup*`、`package/pickup`、`order/deliver-package`、`order/undelivered`、`package/undelivered`、`order/arrived`、`proof`/`proof-batch`/`proof-image` | P1 |
| 扫码页 | `openScanModal`（zxing） | `package/pickup`（扫完调用） | P1 |
| 拍照/凭证预览 | `CaptureActivity`、`proofPreview` | `proof*`、`deliver-package` | P1 |
| 路线页 | `route` | `route/plan`、`rules`、`task-order` | P2 |
| 导航页 | `nav` 全部 | `nav/preflight|route|session|progress|action|sync|group-stops`、`trip` | P2 |
| 到站通知/播报/录音 | `navArrival*` | `arrival-notice/*` | P2 |
| 客户位置/交通 | `navCustomer*`、`navTraffic*` | `customer-locations`、`order/customer-location`、`traffic/*` | P2 |
| 我的 | `me` | `home`、`geo/*`、`duty*`、`whatsapp/*`、`logout` | P1（家庭地址/值班可 P2） |

## 4. 多语言与主题

- 语言：zh-Hans / zh-Hant / en-AU（`app.html` 用 `rt(简,繁,英)` 内联三语；原生编译进 strings/strings.xml 或 shared 资源，约 189+ 条需迁移，导航播报文案另有 `navEn*`/`navWpIntWords` 等英文数字读法逻辑）。
- 主题：`bris`（浅色品牌）与 `classic`（深色经典）；原生用同一套色板 token（MaterialTheme / SwiftUI Color set），不做 WebView 主题切换。

## 5. 明确不在原生 MVP 的功能（可后补）

- 测试模式界面（`testMode` 开关仅影响接口返回，原生只按返回渲染）。
- H5 的调试面板（`navDebug*`）、地图引擎切换（Leaflet/MapLibre 切换）、瓦片 IndexedDB 缓存细节（原生改为磁盘瓦片缓存）。
- 浏览器兜底入口 `courier.html` 与 `?theme=` 参数（原生无需）。