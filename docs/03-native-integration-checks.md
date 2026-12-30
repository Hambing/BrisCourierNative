# 原生接入三项前置核对（阶段 0）

> 对应阶段 0 需要先核清的三件事：① 接口是否全为纯 JSON；② 网关 URL 受控对原生请求如何放行；③ 导航引导到底有多少还在前端。
> 结论均来自当前源码（2026-12-30），并给出原生侧的处理方案建议。

---

## 1. 接口 JSON 纯度 & 网关拦截契约

### 1.1 业务层：是纯 JSON

- `BrisHttp.JsonAsync` / `BrisHttp.FailAsync`（`BRISStore.Core/Api/BrisHttp.cs`）：成功与失败都输出 `application/json; charset=utf-8`，失败体固定 `{ok:false, error, detail?, retryable}`，不会返回 HTML。
- 例外只有 3 个**二进制流接口**（不是 HTML、也不是 JSON）：
  - `GET /api/courier/verification-photo`（图片）
  - `GET /api/courier/proof-image`（图片）
  - `GET /api/courier/arrival-notice/{id}/recording`（音频）
- 原生解析策略：写一个响应拦截器——按 HTTP 状态 + `Content-Type` + `X-Depoter-Guard` 头分流，只有 `application/json` 才进 JSON 解析，二进制路径单独走字节流下载。

### 1.2 网关层：会在业务之前拦截，返回 HTML 或 JSON

`Depoter.Gateway/Infrastructure/UrlAccessMiddleware.cs`（URL 受控）：

| 场景 | 判定 | 响应 |
|---|---|---|
| 管理面/豁免路径 | `Exposure.IsManagementRequest`、`UrlAccessOptions.DefaultExemptPaths`（`/__depoter`, `/__site`, `/.well-known`, `/health*`, `/robots.txt` 等）或配置的 `ExemptPaths` / `UrlWhitelist` | 直接放行到业务 |
| 规则未启用/未命中 | `runtime.Enabled=false` 或无匹配规则 | 放行 |
| 已有合法通行 Cookie 且服务端授权有效 | `__depoter_ua_pass` + `UserAccessGrantStore` | 放行（临期滑动续期） |
| **按用户模式**：无访客 Cookie | HTML 请求：返回防刷挑战页（响应头 `X-Depoter-Guard: user_access_challenge`，状态码取规则 `StatusCode`，默认 403）；非 HTML 请求（API/AJAX/静态资源）不建 pending | API：JSON `{ "ok": false, "code": "user_access_pending", "message": "Loading, please wait.", "ip": "..." }` + 头 `X-Depoter-Guard: user_access` + `Cache-Control: no-store` |
| **按用户模式**：有访客 Cookie 但未放行 | HTML 请求：返回等待放行页（脚夫端专用皮肤 `url-access-courier.html`，`IsCourierRequest` = 路径以 `/brisstore/courier` 开头 **或** UA 含 `BRIS-CourierApp`）；非 HTML 请求 | API：同上 `url_access_pending` JSON + `X-Depoter-Guard: user_access` |
| **按用户模式**：已放行 | 访客 Cookie 与授权同时有效 | 放行，并视情况续期 `__depoter_ua_pass`、补发 `__depoter_ua_vid` |
| 黑名单命中 | `UrlBlacklist` | 403（即使有授权也不放行） |
| Cookie 模式（另一授权方式） | 放行后下发 Cookie、不再校验 IP | 同上思路 |

> 关键点：**`/__depoter/*` 协议路径永远豁免**，且 URL 受控只负责放行闸门，不绕过 BotDefense/GeoGuard/TrafficGuard/限流——原生请求仍要带正常 UA 与（如启用）Bot 挑战 Cookie。

### 1.3 原生统一拦截规则（写进共享层 `ApiClient` 拦截器）

1. `X-Depoter-Guard: user_access`（无论 HTML 还是 JSON、任何状态码）→ 抛出领域异常 `UrlAccessPendingException` → 路由到**原生等待授权页**，**不清除** `bris_courier*` 脚夫会话 Cookie。
2. HTTP 401 且 `error` 为 `COURIER_NOT_VERIFIED` / `RIDER_SESSION_EXPIRED` / `COURIER_CREDENTIAL_REQUIRED` → 抛 `CourierAuthException(code)` → 路由到登录/花名核验页。
3. 其余 4xx：直接读 `error/detail` 展示；`retryable=true`（408/429/5xx）才进退避重试/离线队列。
4. `Content-Type` 非 JSON 且不在二进制白名单 → 记录异常响应体（截断）并上报，作为“以后不再瞎猜白屏”的埋点。

---

## 2. 网关 URL 受控“按用户放行”的原生接入方案

### 2.1 现有 H5 协议（源码实锤，原生可直接复刻或由网关补 JSON 协议）

配置与 Cookie（`Gateway.Core/Diagnostics/UserAccess.cs`、`UrlAccessOptions.cs`）：

- Cookie：`__depoter_ua_vid`（访客身份，默认 365 天）、`__depoter_ua_pass`（放行通行证，默认 365 天，临期滑动续期）；`Pass` 校验时服务端授权存储为最终依据，后台撤销/到期立即失效。
- 服务端路径（均在 `/__depoter` 豁免前缀下）：
  - `POST /__depoter/user-access/verify`
  - `GET /__depoter/user-access/check?kind=visitor|pass`
  - `GET /__depoter/url-access/status?token=<STATUS_TOKEN>`
  - `POST /__depoter/url-access/label`

现有流程（`url-access-courier.html` + `UrlAccessMiddleware`）：

1. 浏览器首次 GET 受保护页 → 403 HTML 挑战页，页面里嵌 `{token, bits}`。
2. 前端做工作量证明：找 `answer ∈ [0, 100000000]`，使 `FNV1a32(token + ":" + answer)` 的低 `bits` 位为 0（`BotDefense.cs TryVerifyAnswer`；`bits` 取 4–20；token 有效期 ±300 秒）。
3. `POST /__depoter/user-access/verify {token, answer}` → 服务端下发 `__depoter_ua_vid`（访客 Cookie），返回 `{ok:true}`。
4. 重新 GET 页面 → 返回等待页 HTML（`url-access-courier.html`），页面内嵌 `STATUS_TOKEN`，每 4 秒轮询 `GET /__depoter/url-access/status?token=...`。
5. 页面还会 `POST /__depoter/url-access/label {token, label}`（司机名/设备标签，存 `localStorage.bris_ua_label`），后台“待放行”列表据此显示“司机：xxx”。
6. 后台放行后，轮询响应下发 `__depoter_ua_pass`；页面 `location.reload()` 进入正常页面。之后带 `__depoter_ua_pass` 即可长期访问（服务端撤销立即失效）。

### 2.2 原生两个可选实现

**方案 A：原生复刻现有协议（不改网关）**
- 首次请求发现 `X-Depoter-Guard: user_access_challenge` → 从 HTML 里正则解析 `{token, bits}` → 原生 Kotlin/Swift 实现 FNV-1a 32 位 PoW（16 bit 期望 ~3 万次迭代，毫秒级）→ `POST verify`（CookieJar 自动存 `__depoter_ua_vid`）→ 重新请求页面：要拿到 `STATUS_TOKEN` 只能解析等待页 HTML 里 `statusUrl = "/__depoter/url-access/status?token=..."`（或用正则提取），**依赖 HTML 结构**，网关改版容易碎。
- 优点：网关零改动；缺点：HTML 解析脆弱、状态只能是 200 / 文案靠猜，原生等待页的进度/错误提示不完整。

**方案 B：网关补一个原生 JSON 握手机制（推荐，改动小、长期稳）**
建议在 `UrlAccessMiddleware` 增加 2 个 `__depoter` 豁免 JSON 端点（或扩展现有端点返回 JSON）：
- `POST /__depoter/url-access/app/start`：入参 `{path, label?}`（或 UA 含 `BRIS-CourierApp` 自动识别）→ 返回
  `{ok:true, allowed:true}`（已放行） 或 `{ok:true, allowed:false, challenge:{token,bits}}`（需挑战）或 `{ok:false, code:"url_access_blacklisted"}`；
- `POST /__depoter/url-access/app/verify`：入参 `{token, answer, label}` → 校验 PoW、下发 `__depoter_ua_vid`、写入司机标签，返回 `{ok:true, visitor:true, statusToken, pollMs:4000}`（也可复用现有 verify + 校验后直接返回 statusToken）；
- 现有 `GET /__depoter/url-access/status?token=` 已返回 `{ok, allowed, ...}` 并在放行时下发 `__depoter_ua_pass`，原生轮询即可；
- 原生等待授权页展示：站点、设备码/标签输入（司机名）、等待状态、每 4s 轮询、放行后自动进主页；后台 Traffic 待放行列表继续显示“司机：xxx”，撤销后原生下次请求即可感知回等待页。
- 若希望保留后端现有“司机标签”链路，标签提交仍走 `POST /__depoter/url-access/label {token,label}`（原生可直接 POST JSON，无需改）。

**建议**：阶段 1 先用方案 A 打通联调（不动网关，最快验证），同时把方案 B 作为网关侧小改造排入阶段 1（约 0.5–1 人日：加 2 个端点 + 1 个测试），原生随后切到方案 B 的 JSON 协议，等待页完全原生化，不再和 HTML 耦合。

### 2.3 原生注意事项

- CookieJar 必须持久化（Android `CookieManager`/OkHttp `PersistentCookieJar` 或 DataStore 序列化；iOS `HTTPCookieStorage` + 手动持久化），且**同一站点**的 `__depoter_ua_vid`/`__depoter_ua_pass`/`bris_courier*` 都能被带出；HTTPS 下 Cookie 是 `HttpOnly`，不能读 JS 也不需要读。
- UA 固定追加 `BRIS-CourierApp/<version>`（与现有 App 一致，也便于网关 `IsCourierRequest` 识别）。
- 设备标签：用司机名（花名/固定账号名）+ 设备型号（如“张三 · HONOR XXX”），存本地，首启/换账号时上报；供后台待放行列表识别。
- 重放：放行前所有业务请求都会被拦成 `url_access_pending`，原生进入等待页后暂停业务轮询，放行后再恢复定时刷新。

---

## 3. 导航能力服务端/前端边界（最大工作量项）

### 3.1 已在服务端（原生直接调用）

| 能力 | 接口/实现 |
|---|---|
| 算路（Mapbox Directions 主 + OSRM/Valhalla 兜底，Token 只在服务端） | `POST /api/courier/nav/route` → `NavRouteService` |
| 导航前预检（订单归属/状态/回程） | `POST /api/courier/nav/preflight`（`LocationTracking.NavPreflightAsync`） |
| 导航会话读写（目标 + 剩余站点顺序、跨设备/刷新恢复） | `GET/POST /api/courier/nav/session`（`CourierNavService.SaveSessionAsync` / `LocationTracking.GetNavSessionAsync`） |
| 到站/离站状态机（稳定到站、离站超时自动暂缓、`nearAction: auto/wp_enter/confirm/waiting/none`、`weakAcc`） | `POST /api/courier/nav/progress`（`CourierNavService.ProgressAsync`，服务端裁决） |
| 用户动作唯一入口（暂缓/取消暂缓/选站/手动到站/重排/加家庭地址） | `POST /api/courier/nav/action` |
| 途经点分组（同地址 80m / 距离 40m 阈值可配） | `GET/POST /api/courier/nav/group-stops` |
| 本趟选单持久化 | `GET/POST /api/courier/trip`（`CourierWorkState`） |
| 导航状态同步（到访不遇恢复/前方数量） | `POST /api/courier/nav/sync` |
| 到站通知评估/同步/列表/录音 | `arrival-notice/evaluate|sync|list|{id}/recording`（`ArrivalNoticeService`，3.5.3 起播报动作/消失时间/去重都服务端裁决） |
| 交通事件缓存 + 避让评分/选线/绕行算路 | `GET traffic/events` + `POST traffic/plan`（`annotate/score/select/route`，旧本地算法保留兜底） |
| 客户实时位置状态（active/expired） | `GET customer-locations`、`GET order/customer-location` |
| 路线优化与顺序持久化 | `POST route/plan`、`GET rules`、`GET/POST task-order` |

### 3.2 仍在 `app.html` 里、原生必须重写（或迁服务端）的部分

`app.html` 共有 **800+ 个 JS 函数，其中导航相关 `nav*` 约 400 个**，属于客户端职责的主要有：

1. **地图渲染与图层**：MapLibre/Leaflet 双渲染器、路线线、车标/箭头、站点标记、客户位置标记、交通图层、瓦片缓存（IndexedDB）与瓦片代理（`navCreateMapLibreRenderer`、`navLeaf*`、`navTileCache*` 等）→ 原生换成 MapLibre Native / Google Maps，瓦片磁盘缓存自己实现。
2. **沿路线定位与吸附**：沿轨迹投影（`navProjectAlongGeom`、`navAlongSegIndex`）、GPS 漂移过滤与吸附（`navSnapRunMatch`、`navFixSnapLimit`）、运动融合/预测（`navMotion*`、`navAdvanceMotion*`）、航向/速度估计（`navBearing`、`navCurrentBearing`、`navSpeed*`）→ 原生用定位 SDK + 自己写轻量吸附/滤波（或简化：原生直接用系统定位 + 服务端 `nav/progress` 判定）。
3. **转向引导（turn-by-turn）**：当前 step 选择（`navCurrentGuideStep`、`navFindStep`）、下一步距离（`navNextTurnDist`）、转向动作文案三语映射（`navManeuverText`、`navStepKind`、`navEnClockWords` 等英文数字读法）、车道引导（`navLaneGuideFor`、`navDrawLaneGuide`、`navExtractLaneSets`）、语音播报文本拼装与节流（`navAnnounceTexts`、`navSpeak`、`navSpeech*`）→ **原生必写**（建议做成共享层纯 Kotlin 模块 + golden 用例，Android/iOS 共用）。
4. **偏航检测与重算**：`navOffRouteLimit`、`navUpdateOffRoute`、`navReroute`（按定位误差与车道动态调阈值，偏航/手动触发重新调 `nav/route`）→ 原生重写（或把“偏航判定”并进 `nav/progress` 由服务端返回建议重算）。
5. **途经点/暂缓/离站交互**：`navWp*`（途经点面板、逐点确认）、`navLeave*`（离站原因/倒计时）、`navArrival*`（到站通知录音、播报、提示音）→ 原生 UI 重写，判定逻辑复用服务端 `nav/progress|action|arrival-notice/sync`。
6. **本地兜底**：无网络时缓存路线与当前 step、离线语音；`navTraffic*` 本地兜底旧算法（服务端失败时）。

### 3.3 结论与建议

- **边界一句话**：路线几何、到站/离站/暂缓/到站通知/交通决策已在服务端；**“沿路线进度 + 转向文案 + 车道 + 偏航阈值 + 语音文本 + 地图渲染”还在前端**，这部分是原生导航的主要重写量。
- 建议阶段 1 先做“**最小可用导航**”：地图渲染（MapLibre Native）+ 直线/几何跟随 + `nav/route` + `nav/preflight` + `nav/progress` + `nav/action` + 简化引导（step 文本 + 距离 + TTS），偏航用固定阈值（如 40–60m 或服务端建议）；阶段 2 再补齐车道引导、英文读法、运动融合与交通避让，并把偏航/逐步引导文案逐步迁到服务端（`nav/progress`/`nav/route` 返回 `guide:{instruction, distance, lane}`，双端一致且以后不用两端同步改文案）。
- 估算：导航模块（原生地图 + 引导 + 播报 + 偏航 + 到站联动）约 **6–10 人日**（Android），是前 3 大工作量之一；纯文案/步骤逻辑可抽成 shared 纯函数减少双端重复。

---

## 4. 统一请求约定（共享层 `ApiClient` 规格）

| 项 | 约定 |
|---|---|
| Base URL | `https://<选中站点>/brisstore` |
| UA | 默认平台 UA + ` BRIS-CourierApp/<appVersion>`（保持与现网 App 一致） |
| 头 | `Accept: application/json`；POST `Content-Type: application/json`；支持 br/gzip 自动解压 |
| Cookie | 持久 CookieJar（同站点维度），启动时回填；登出只清 `bris_courier*`，**不清** `__depoter_ua_*`（避免每次退出都要重新等后台放行；`identity/reset` 同理） |
| 超时/重试 | 连接 10s、读写 20s（图片上传 60s）；仅对 `retryable=true`/网络错误做指数退避（1s/2s/4s，最多 3 次）；业务 4xx 不重试 |
| 并发/刷新 | `bundle` 前台 15–30s 或按 `sessionPolicy.refreshSeconds`；心跳按 `sessionPolicy.heartbeatSeconds`（后台前台服务兜底）；`nav/progress` 随定位上报节流（≥1s/次） |
| 时间 | 一律用服务端 `serverTime/serverDate` 做换日/超时判断，不信任设备本地日期 |
| 日志脱敏 | 不记录 Cookie 值、密码、手机号；失败响应记录 `status/guard/error/detail/body(≤2KB)` 上报到后台日志通道 |

---

## 5. 阶段 0 结论 & 待拍板

1. 接口面已盘点完（51 路径 / 58 方法+路径，见 `01-api-contract.md`），业务层纯 JSON，二进制接口 3 个需特判。
2. 网关 URL 受控需要原生配合：**短期按方案 A 复刻现有挑战协议，推荐阶段 1 内给网关补方案 B 的 2 个 JSON 端点**，原生等待页完全原生化；需网关侧改动（`UrlAccessMiddleware.cs` + 测试），属于 Happin.Depoter 仓库的小改动。
3. 导航“服务端决策已就位、引导渲染仍在 JS”（`nav*` 约 400 函数）；建议先做最小可用导航，并把 `guide` 文案/车道数据前移到服务端，减少双端各写一套。
4. 待你确认后进入阶段 1：
   - 网关是否同意加方案 B 的 JSON 握手端点（只加不改现有页面行为）；
   - 导航引导文案是“原生各写一套”还是“迁到服务端返回 `guide`”（推荐后者，需 Core 模块加字段）；
   - 阶段 1 范围按 `02-page-feature-flow.md` 第 3 节的 P1 列表（Splash/授权等待/登录核验/任务/扫码/拍照凭证/我的基础）开工。
---

## 6. 落地记录（2026-12-30：方案 B 已实现 + 阶段 1 iOS 原生）

> 节标题以上为阶段 0 核对结论；以下为实际落地状态，以代码为准。

### 6.1 网关原生 JSON 握手（已完成，Happin.Depoter 提交 `03d018f`，分支 `feat/packer`）

- `POST {site}/__depoter/url-access/app/start`，body `{ "path": "/brisstore/api/courier/bundle", "label": "脚夫原生iOS-<姓名>" }`（≤4096 字节）。
  - 放行：`{ ok:true, allowed:true, stage:"granted"|"exempt"|"disabled"|"unrestricted"|"whitelist" }`
  - 需 PoW：`{ ok:true, allowed:false, stage:"challenge", challenge:{ token, bits, verifyPath:"/__depoter/url-access/app/verify" }, pollMs }`
  - 待管理员授权：`{ ok:true, allowed:false, stage:"pending", statusToken, referenceCode, label, pollMs }`
  - 黑名单：`{ ok:true, allowed:false, stage:"blocked", code:"url_access_blacklisted" }`
  - IP 模式：`stage:"ip_pending"`
- `POST {site}/__depoter/url-access/app/verify`，body `{ token, answer, label?, path? }`；校验通过下发 `__depoter_ua_vid` 并返回 `pending`（或直接 `allowed:true`）；失败 400 `{ ok:false, code:"challenge_failed" }`。
- 轮询：`GET {site}/__depoter/url-access/status?token=<statusToken>`（沿用 H5 端点）；放行时下发 `__depoter_ua_pass` + `__depoter_ua_vid`。
- PoW：`Fnv1a32(token + ":" + answer)`（UTF-8，初值 2166136261，乘 16777619，uint32 溢出），`answer ∈ [0,100000000]`，低 `bits` 位为 0；token 有效期 ±300s。
- `BotDefenseMiddleware` / `ProtectionPipelineController` 已将两个新端点加入“始终可达”豁免（仍走 Bot 评分之外的其它防护）。
- 后台待放行列表展示的标签即 `label`（“脚夫原生iOS-姓名”）。

### 6.2 Core 导航引导服务端化（已完成，提交 `01f31cc`）

- `nav/route` 响应新增 `ok:true` + `guide{version,totalM,totalDur,steps[]}`（三语文案 zh/zhHant/en、dist/dur/startM/endM、loc、lane）。
- `nav/progress` 的 body 可带 `alongM`，返回 `guide = { available, stepIndex, totalSteps, type, modifier, name, text, stepDistM, remainingM, arriveInM, lane, next }`。

### 6.3 原生 iOS 阶段 1（BrisCourierNative 仓库 main）

- `shared`（KMP commonMain，`me.happin.briscourier.shared`）：`CourierClient`（Ktor，URL 受控握手 + 业务接口 + 统一 `CourierException`）、`CookieJar`（按 host 持久化 `__depoter_ua_vid/__depoter_ua_pass/bris_courier*`）、`Pow`（FNV-1a 32 位求解/校验）、`Models`、`Sites`。
- `iosApp`（SwiftUI，iOS 15+）：站点选择 → 等待授权页（授权编号可复制，自动轮询放行）→ 固定账号登录 / 游客花名 → 等待管理员批准花名 → 任务列表（取货 / 已到达 / 送达含送达照+现金收款照 / 未送达暂缓）→ 扫码取货（AVFoundation，支持手电筒与手动输入）→ 我的（退出花名 / 清除本机身份 / 切换站点）。
- 构建：GitHub Actions `.github/workflows/ios.yml`（macos-latest，XcodeGen + xcodebuild unsigned archive，产物 `BrisCourier-unsigned.ipa`）。
