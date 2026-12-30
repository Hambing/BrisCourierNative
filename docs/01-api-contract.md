# BRIS 脚夫端 接口契约清单（阶段 0）

> 来源：`Happin.Depoter` 主干源码（BRISStore.Core 3.6.x / Courier 模块 3.5.6，2026-12-30）：
> `Api/BrisRoutes.cs`（路由与鉴权）、`Api/AdminResources.cs`（bundle/verification/proof）、
> `Api/CourierDeliveryService.cs`、`Api/PackagePickupService.cs`、`Api/LocationTracking.cs`、
> `Api/CourierNavService.cs`、`Api/CourierOpsService.cs`、`Api/CourierRoutePlanService.cs`、
> `Api/ArrivalNoticeService.cs`、`Api/CustomerLocationService.cs`、`Api/TrafficPlanService.cs`、
> `NavRouting/NavRouteService.cs`、`Api/FixedCourierLogin.cs`、`Api/CourierIdentity.cs`、`Api/BrisHttp.cs`。
> 标注“待实测”的字段表示以源码骨架/关键字提取为主，原生接入联调时需用测试账号抓一次真实响应补全。

## 1. 通用约定

### 1.1 地址与传输

| 项 | 约定 |
|---|---|
| 模块根路径 | `https://<站点>/brisstore`（`app.html` 用 `window.BRIS_BASE` 拼 `base + '/api/courier/...'`） |
| 接口前缀 | `/brisstore/api/courier/*` |
| 响应格式 | `application/json; charset=utf-8`，`Cache-Control: no-store`，`X-Content-Type-Options: nosniff`；≥512 字节且客户端带 `Accept-Encoding: br|gzip` 时压缩（Ktor/OkHttp 自动解压） |
| 统一失败体 | `{ "ok": false, "error": "<CODE>", "detail": "<中文说明>", "retryable": true|false }`（`BrisHttp.FailAsync`：5xx / 408 / 429 时 `retryable=true`） |
| 成功体 | 绝大多数为 `{ "ok": true, ... }`；个别接口直接返回业务对象（如 `geo/*`、`rules`、`nav/route`、`route/plan`、`traffic/*`） |
| 二进制响应（非 JSON） | `GET verification-photo`（图片流）、`GET proof-image`（图片流）、`GET arrival-notice/{id}/recording`（音频流）——原生必须按字节流处理，不能按 JSON 解析 |
| 请求头 | `Accept: application/json`；`Content-Type: application/json`；UA 统一携带 `BRIS-CourierApp/<version>`（网关 `IsCourierRequest` 与后台识别 App 来源用，见 03 文档） |
| 设备标识 | 登录/核验时客户端自造并持久化 `deviceToken` / `device_token`，同时传 `deviceLabel` / `device_label`；同一设备必须保持不变 |

### 1.2 Cookie 与登录态（原生用持久 CookieJar）

| Cookie | 签发接口 | 有效期 | 说明 |
|---|---|---|---|
| `bris_courier` | 核验通过 / `verification` 批准后 `IssueSession` | 12h，`HttpOnly`、`SameSite=Lax` | 流动花名会话；每次请求 `ResolveDetailed` 续租 3h，3h 无心跳释放花名（`RIDER_SESSION_EXPIRED`） |
| `bris_courier_fixed` | `fixed/login` 成功 | 传输层 400 天 | 固定脚夫免登录凭证；实际保留时长由服务端 `courier_fixed_sessions` + 后台配置 `fixedCourierRetentionHours` 决定，`fixed/session` 每次确认是否超时 |
| `bris_courier_pending` | 提交 `verification` 后 | 12h | 待审核设备凭证，只用于查询自己的审核状态/照片 |
| `__depoter_ua_vid` | 网关 `/__depoter/user-access/verify` | 365 天（`VisitorCookieDays`） | 网关 URL 受控“按用户放行”的访客身份 |
| `__depoter_ua_pass` | 网关 `url-access/status` 轮询放行后下发 | 365 天（`PassCookieDays`），临期滑动续期 | 网关 URL 受控访问通行凭证；服务端撤销/到期立即生效 |

会话解析失败（`ResolveDetailed`）返回的统一错误码：

| HTTP | error | 含义 |
|---|---|---|
| 401 | `COURIER_NOT_VERIFIED` | 没有有效脚夫会话（未选花名/未核验/凭证缺失） |
| 401 | `RIDER_SESSION_EXPIRED` | 超过 3 小时未心跳，花名占用已释放，需重新核验 |
| 401 | `COURIER_CREDENTIAL_REQUIRED`（部分接口 403） | 待审核设备凭证缺失/不匹配 |
| 403 | `COURIER_SUSPENDED` | 账号被后台暂停接单 |
| 401/403 | （网关拦截）`url_access_pending` 等 | 见 03 文档：响应头 `X-Depoter-Guard: user_access`，体内 `{ok:false,code,message:"Loading, please wait.",ip}` |

### 1.3 鉴权分层

- **L0 无需会话**：`fixed/session`、`fixed/login`、`identity/reset`、`logout`、`verification`、`verification-config`、`verification-photo`、`rider-availability`。每个接口内部另做限流或 pending 凭证校验。
- **L1 需已核实脚夫会话**（`bris_courier` 或 `bris_courier_fixed`）：其余全部 `/api/courier/*`。身份（花名/owner/设备）一律取服务端会话，**不接受请求体自报身份**。
- 限流：`fixed/login` 失败或过频返回 `429` + `Retry-After: 60`、`error=RATE_LIMITED`。

---

## 2. 接口总表（共 51 个路径 / 58 个“方法+路径”）

### 2.1 登录、身份与核验（L0 为主）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 1 | GET | `/api/courier/fixed/session` | — | 固定脚夫登录态状态 JSON（`FixedCourierLogin.StatusJson`：是否携带凭证/是否超时/到期时间等，**待实测补全字段**） | — |
| 2 | POST | `/api/courier/fixed/login` | `{account|username|email, password, deviceToken|device_token, deviceLabel|device_label}`（密码 6–128 位） | 成功载荷（账号/花名/到期），并发 `bris_courier_fixed` | 400 `MISSING_CREDENTIALS`；401 `INVALID_CREDENTIALS`；409 `FIXED_RIDER_NAME_CONFLICT`；429 `RATE_LIMITED` |
| 3 | POST | `/api/courier/identity/reset` | — | `{ok:true}`，清会话/释放花名/清 pending | — |
| 4 | POST | `/api/courier/logout` | — | `{ok:true}`，注销脚夫会话并静默下线 | — |
| 5 | GET | `/api/courier/verification-config` | — | `{ok, verificationRequired, selfieEnabled, allowDuplicateVerification, pendingLeaseMinutes, activeLeaseHours, fixedCourierRetentionHours, testMode}` | — |
| 6 | GET | `/api/courier/rider-availability` | 花名列表由服务端配置 `RiderDirectory` 决定，**入参（是否带 query）待实测** | 各花名 `{可用/被占用类型/到期时间}` 批量状态 | — |
| 7 | GET/POST | `/api/courier/verification` | GET：查本人 pending/approved 状态；POST：`{owner_id, device_token, rider_name, device_label, force?, photo_data?}`（`photo_data` 为自拍 data URL；开启自拍时必填） | POST：`{ok, id, status:"pending"}`；已批准则直接 `status:"approved"` 并下发 `bris_courier` | 400 `BAD_BODY`/`BAD_PHOTO`/`PHOTO_REQUIRED`；403 `COURIER_CREDENTIAL_REQUIRED`；409 `RIDER_OCCUPIED`/`RIDER_VERIFY_PENDING` |
| 8 | GET | `/api/courier/verification-photo` | `?id=`（验证记录 id）或按 pending 凭证取本人照片 | **图片二进制流**（非 JSON） | 403 `COURIER_CREDENTIAL_REQUIRED`；404 `PHOTO_NOT_FOUND`；400 `BAD_ID` |

### 2.2 首页、家庭地址、地理编码与值班（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 9 | GET/POST/DELETE | `/api/courier/home` | POST：家庭地址对象（`CourierHomeStore.Save`，字段：地址/坐标，**待实测**） | `{ok, home}` | 405 `METHOD_NOT_ALLOWED` |
| 10 | POST | `/api/courier/geo/search` | `{query, suburb?, state?, postcode?}`（或 `p_*`） | 地址候选（GeoService 结果，**待实测**） | — |
| 11 | POST | `/api/courier/geo/resolve` | `{placeId?, query?, suburb?, state?, postcode?}` | 解析结果 | — |
| 12 | POST | `/api/courier/geo/reverse` | `{lat, lng}` | 反向地理结果 | 400 `BAD_DESTINATION_COORDS` |
| 13 | GET | `/api/courier/duty` | — | `{ok, duty, blockers[], blockerCount, serverTime}` | — |
| 14 | POST | `/api/courier/duty/on` | — | `{ok, duty}`；暂停接单时 403 | 403 `DUTY_SUSPENDED`、`COURIER_SUSPENDED` |
| 15 | POST | `/api/courier/duty/off` | — | `{ok, duty}`；有未处理事项时 409 带 `blockers[]` | 409 `DUTY_OFFLINE_BLOCKED` |

### 2.3 心跳、位置、到达/暂缓（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 16 | POST | `/api/courier/session/heartbeat` | — | `{ok, rider, sessionId, heartbeatSeconds, leaseHours, expiresAt, serverTime}`；同时续租 3h | 401 `RIDER_SESSION_EXPIRED` |
| 17 | POST | `/api/courier/location/track` | 定位批次：`{lat, lng, accuracy|accuracyM|acc, ...轨迹/速度/航向字段}`（`LocationTracking.IngestAsync`，**待实测补完整字段**） | 入库结果 + 服务端到达判定 | 400 `BAD_BODY` |
| 18 | POST | `/api/courier/order/arrived` | `{orderNo|order_no, lat?, lng?, accuracy?}` | `{ok, orderNo, alreadyArrived, arrivedAt}` | 404 `ORDER_NOT_FOUND`；409 `ORDER_NOT_OUT_FOR_DELIVERY`/`RETURN_DELIVERY_PENDING`/`TOO_FAR_FROM_STOP` |
| 19 | POST | `/api/courier/order/undelivered` | `{orderNo, reason, note?, clientAttemptId?, photoProofId?, lat?, lng?, accuracy?, auto?}` | `{ok, orderNo, ...}`；`auto=true` 为自动到访不遇（必须带定位） | 404 `ORDER_NOT_FOUND`；409 `ORDER_NOT_OUT_FOR_DELIVERY`/`STILL_AT_STOP`；400 `LOCATION_REQUIRED` |
| 20 | POST | `/api/courier/package/undelivered` | `{orderNo|packageNo, reason, note?, clientAttemptId?, ...}` 整包原子暂缓 | `{ok, ...}` 同包订单统一尝试次数/幂等键 | 400 `BAD_ORDER_NO` 等 |

### 2.4 取货、妥投（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 21 | POST | `/api/courier/order/pickup` | `{orderNo|order_no, packageNo|package_no}` | `{ok, packageNo, alreadyPicked}` | 400 `BAD_ORDER_NO`/`BAD_BODY`；404 `ORDER_NOT_FOUND_OR_NOT_YOURS`/`PACKAGE_NOT_FOUND_OR_NOT_YOURS`；409 `ORDER_NOT_TODAY`/`PACKAGE_PACKING`/`PACKAGE_NOT_PICKABLE` |
| 22 | POST | `/api/courier/order/pickup-batch`（别名 `package/pickup-batch`） | `{orders:[...]}` 或 `{packages:[...]}` | 按包裹归并结果：每包 `{ok, packageNo, orderNo, error?, message?, alreadyPicked}` + 汇总 `{ok, failedCount...}` | 400 `BAD_ORDER_NO` |
| 23 | POST | `/api/courier/package/pickup`（扫码接单/取货） | `{packageNo|package_no|code}`（支持扫到 SO 订单号，服务端解析） | `{ok, ...包裹/订单状态}`（支持自助接单模式） | 400 `BAD_PACKAGE_NO`；404 `ORDER_NOT_FOUND`/`PACKAGE_NOT_FOUND_OR_NOT_YOURS`；409 `PACKAGE_NOT_PICKABLE`/`PACKAGE_CLAIMED_BY_OTHER`/`PACKAGE_PACKING`/`PACKAGE_NOT_TODAY`/`SELF_CLAIM_DISABLED`/`EXPRESS_NOT_CLAIMABLE`/`COURIER_OFFLINE`；403 `COURIER_SUSPENDED` |
| 24 | POST | `/api/courier/order/deliver`（旧单包妥投） | `{orderNo, handover, note?}`，`handover` 必填（面对面/放门口/放邮箱/其他位置枚举小写值） | `{ok, orderNo, packageNo, alreadyDelivered}`；现金单未上传付款凭证 409 | 400 `BAD_ORDER_NO`/`BAD_HANDOVER`；404 `ORDER_NOT_FOUND_OR_NOT_YOURS`；409 `ORDER_NOT_OUT_FOR_DELIVERY`/`CASH_PROOF_REQUIRED` |
| 25 | POST | `/api/courier/order/deliver-package`（整包送达+凭证，当前主用） | `{orderNo|order_no, packageNo?, handover, note?, 凭证字段(photos/...)}`（`AdminResources.CourierDeliverPackageAsync`，**凭证字段名待实测**） | `{ok, ...}` 同事务保存照片、现金规则、整包送达 | 400 `BAD_BODY`/`BAD_ORDER_NO`/`BAD_HANDOVER`；403 `ORDER_ACCESS_DENIED`；409 同 23/24 |
| 26 | POST | `/api/courier/proof` | `{orderNo, packageNo?, data:"data:image/jpeg|png|webp;base64,...", note?, kind?:"delivery"}` | `{ok, id, url, storagePath, bytes, orderNos}` | 400 `BAD_BODY`/`BAD_IMAGE_TYPE`；403 `ORDER_ACCESS_DENIED`；413 `IMAGE_TOO_LARGE`（≤3MB） |
| 27 | POST | `/api/courier/proof-batch` | `{orderNo?, packageNo?, photos:[...]}`（一次最多 12 张） | 批量保存结果 | 400 `BAD_PHOTO_COUNT`/`BAD_IMAGE_TYPE`/`BAD_BODY`；403 `ORDER_ACCESS_DENIED`；413 `IMAGE_TOO_LARGE`（单张 ≤3MB） |
| 28 | GET | `/api/courier/proof-image` | `?id=<proofId>`（脚夫端强制 `kind=delivery`） | **图片二进制流** | 400 `BAD_ID`/`BAD_KIND`；404（不存在/无权） |

### 2.5 任务包、路线规划与任务排序（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 29 | GET | `/api/courier/bundle` | — | **核心聚合接口**，顶层字段：`ok, rider, ownerId, fixed, config, serverDate, orders[], proofs[], orderProofStatus, pickupByOrder, pickupByPackage, routePickup{ok,blocked[]}, packageCash, packages[], waveBuckets[], activeWaveKey, taskGroups{activeWaveKey,runnableOrderNos}, taskView, trip, sessionPolicy{heartbeatSeconds,refreshSeconds}, duty, taskState, verification, fixedRetentionHours, home, serverTime` | 401 `COURIER_NOT_VERIFIED` |
| 30 | POST | `/api/courier/route/plan` | `{points:[{...lat/lng/...}]}`（服务端路线优化 `CourierRoutePlanService.Plan`，**其余参数待实测**） | `{ok, ..., stops:[{orderId,lat,lng}]}` | — |
| 31 | GET | `/api/courier/rules` | — | 规则对象（路线/到站/刷新/现金等规则子集，**待实测字段**） | — |
| 32 | GET/POST | `/api/courier/task-order` | GET `?waveKey=`；POST body 带 `waveKey` + 顺序 `orderKeys` 等 | GET：`{ok, rider, waveKey, orderKeys[]}`；POST：`{ok, rider, waveKey, orderKeys[], dropped}` | — |

### 2.6 导航、算路、到站通知与交通（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 33 | POST | `/api/courier/nav/route` | `{start:{lat,lng}, stops:[{lat,lng,...}], avoidPolygons?[...], ...}`（Mapbox Directions 主 + 自建 OSRM/Valhalla 兜底，Token 仅服务端；**完整入出参待实测**） | 路线结果（legs/steps/geometry/totalDist 等，`NavRouteResult`） | 400 `BAD_ROUTE_REQUEST`；503/502 类 `ROUTE_UNAVAILABLE` 等 |
| 34 | POST | `/api/courier/nav/preflight` | 导航前预检（订单归属/状态/待回程；入参**待实测**） | 预检结果（是否可导航/阻塞项） | 400/409（业务拒绝） |
| 35 | GET | `/api/courier/nav/session` | — | 当前导航会话（目标 + 剩余站点顺序） | — |
| 36 | POST | `/api/courier/nav/session` | `{active:false}` 关闭；或 `{state:{target:{...},...}, force?}` 保存快照（≤大小上限） | `{ok, active, ...}` | 400 `BAD_SESSION`；413 `SESSION_TOO_LARGE` |
| 37 | GET | `/api/courier/trip` | — | 本趟选单（跨设备/刷新恢复；`CourierWorkState.ReadTrip`） | — |
| 38 | POST（路由未限方法） | `/api/courier/trip` | 入参见 `TripAsync`（**待实测**） | 保存/更新本趟选单 | — |
| 39 | POST | `/api/courier/nav/progress` | `{lat, lng, accuracy?, proofOpen?, walkMode?, ...}`（GPS 上报后服务端裁决稳定到站/离站超时自动暂缓） | 推进后的导航状态（`BuildStatePayload`：`ok, active, ...`，**字段待实测**） | 400 `LOCATION_REQUIRED`/`BAD_BODY` |
| 40 | POST | `/api/courier/nav/action` | `{action: "hold"|"release_hold"|"select_stop"|"manual_arrive"|"reorder"|"append_home", ...}`（唯一用户动作入口） | 动作后的状态（`ok, active, manual, reordered, changed...`） | 400（如 `REORDER_FAILED` 等） |
| 41 | GET/POST | `/api/courier/nav/group-stops` | POST 带 `{stops:[...]}`（同地址 80m / 距离 40m 可配置阈值由服务端计算） | 途经点分组结果 | — |
| 42 | POST | `/api/courier/nav/sync` | 当前导航目标与站点顺序同步（入参**待实测**） | 同步结果 | — |
| 43 | GET | `/api/courier/customer-locations` | `?orderNos=a,b,c` | `{ok, items, primary, serverTime}`（服务端决定 active/expired） | — |
| 44 | GET | `/api/courier/order/customer-location` | `?orderNo=`（或 `order_no`） | `{ok, ...}`（`ReadState`；过期/关闭返回 inactive） | 400 `ORDER_NO_REQUIRED`；404 `ORDER_NOT_FOUND` |
| 45 | GET | `/api/courier/traffic/events` | —（服务端缓存与统一模型） | 交通事件列表（上游失败静默降级） | — |
| 46 | POST | `/api/courier/traffic/plan` | `{action:"annotate"|"score"|"select"|"route", events?, coords?/candidates?/stops?, bufferM?, avoidHighway?, avoidToll?}` | `{ok, ...}`（annotate/score/select 纯算法；route 走算路） | `ROUTE_UNAVAILABLE` |
| 47 | POST | `/api/courier/arrival-notice/evaluate` | `{orderNos:[...]}` 或 `{orderNo}` 或 `{packageNo}`（评估是否进入提前通知窗口/围栏；通过则复用/创建会话） | 成功 `{ok:true, trigger:true/false, reason?, detail?, ...}`；失败 400 | 400 `BAD_BODY`/`ARRIVAL_NOTICE_*`（`reason`: DISABLED/ORDER_NOT_FOUND/RETURN_PENDING/NAV_DONE/NAV_HOLD/NAV_LEAVE/NAV_NEAR_ACTIVE 等） |
| 48 | POST | `/api/courier/arrival-notice/trigger` | 兼容旧入口（测试模式只建模拟会话） | 同 47 | 400 `ARRIVAL_NOTICE_*` |
| 49 | GET | `/api/courier/arrival-notice/list` | `?afterId=`（可选，增量拉 20 条） | 到站通知列表（`ListForRider`） | — |
| 50 | POST | `/api/courier/arrival-notice/sync` | 当前站会话匹配/去重/播报动作/消失时间/是否可评估统一由服务端裁决（入参**待实测**） | 同步结果（播报动作等） | — |
| 51 | GET | `/api/courier/arrival-notice/{id}/recording` | 路径参数 `{id}`=会话 id（仅本人） | **通话录音二进制流** | 404/403（非本人/不存在） |

### 2.7 WhatsApp 绑定（L1）

| # | 方法 | 路径 | 请求要点 | 响应要点 | 主要错误码 |
|---|---|---|---|---|---|
| 52 | POST | `/api/courier/whatsapp/bind` | `{phone, device_label?}`（手机号归一化为 E.164） | `{ok, status, message}`（status: active/pending_code…） | 400 `WHATSAPP_ERROR`；409 `PHONE_IN_USE`/`CHANNEL_LOCKED` |
| 53 | GET | `/api/courier/whatsapp/status` | — | `{ok, channel}` | — |

---

## 3. 接入要点与待实测清单

1. **状态码语义**：4xx 中除 408/429 外均为业务拒绝（`retryable=false`），客户端不应自动重试；429 和 5xx 可退避重试；`Retry-After` 头仅 `fixed/login` 明确返回 60s。
2. **幂等与防重**：`order/undelivered`、`package/undelivered` 带 `clientAttemptId` 幂等键；`order/arrived`、`order/pickup`、`order/deliver` 具备 `alreadyXxx` 幂等语义，离线队列重放安全。
3. **核心数据形状待实测**：`bundle` 内 `orders[]`/`packages[]`/`taskView`/`proofs[]`/`config` 的字段全集，以及 `nav/route`、`nav/progress`、`nav/session`、`traffic/events`、`duty.duty`、`rules`、`rider-availability`、`fixed/session` 的精确 JSON——阶段 1 第一天用测试账号对真实站点抓一遍响应后，固化为共享层 `kotlinx.serialization` DTO（把真实 JSON 存成 `shared/src/commonTest/resources/golden/*.json` 做回归）。
4. **图片上传**：`proof`/`proof-batch`/`verification.photo_data` 都走 data URL（≤3MB），原生要先把相机照片压到 ≤1600px 长边 / JPEG 82（沿用现有 `CaptureActivity` 参数）再 base64。
5. **旧接口兼容**：`order/pickup-batch` 与 `package/pickup-batch` 是同一处理器；`order/deliver` 与 `order/deliver-package` 并存，原生以 `order/deliver-package` 为主、`order/deliver` 作为旧单兼容；`arrival-notice/trigger` 为旧入口，新代码用 `evaluate` + `sync`。