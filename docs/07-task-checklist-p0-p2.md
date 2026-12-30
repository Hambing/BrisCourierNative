# 原生 iOS 脚夫端 2.3.0 事实任务清单（P0→P2 全量整改）

- 来源：`docs/06-native-vs-web-gap-recheck.md`（30 项：P0 12 项、P1 14 项、P2 4 项）
- 目标版本：**2.3.0**（build 3），产出：`artifacts/BrisCourierNative/2.3.0/BrisCourier-unsigned.ipa`
- 核对方式：代码逐项对照 + shared 单测 + GitHub Actions macOS 编译归档；状态 `[ ]/[x]` 带证据。

## P0（12 项）

- [ ] P0-1 服务端导航会话：接入 `nav/preflight`、`nav/route`、`nav/sync`、`nav/progress`、`nav/session`(GET/POST)、`nav/action`、`nav/group-stops`；启动/恢复/退出与服务器同步；进度由服务端裁决
- [ ] P0-2 路线几何与转向引导：MKMapView 画 polyline、步进步骤/距离/下一转/剩余里程 ETA
- [ ] P0-3 偏航检测与自动重算：按 navPolicy 阈值 + 服务端 `offRoute.confirmed` 触发重算并播报
- [ ] P0-4 语音导航：AVSpeechSynthesizer 播报转向/距离/到站/离站/偏航/限速/到站通知
- [ ] P0-5 到站通知：`arrival-notice/sync` 轮询 + `needEvaluate→evaluate` + 播报/状态展示
- [ ] P0-6 客户实时位置：导航中按 `customerPollMs` 轮询 `customer-locations?orderNos=` 并在地图/卡片显示
- [ ] P0-7 交通事件与避堵：`traffic/events?bbox=` + `traffic/plan annotate` 展示事件/数量并可重算避堵
- [ ] P0-8 导航前置校验：未取货禁止导航；`previewGroup=deferred` 待客服确认禁止导航（路线页/导航页/AppModel 三处）
- [ ] P0-9 导航中路线页锁单：路线页显示锁定态（不可勾选/调序），导航中显示"导航中·顺序已锁定"
- [ ] P0-10 服务端规则 `/api/courier/rules`：拉取并应用 warehouse/navPolicy/dispatch/location/arrivalNotice；自助接单等以 rules 为准
- [ ] P0-11 扫码支持 Code39：AV 元数据类型加 `.code39`（+QR）
- [ ] P0-12 定位跟随服务端规则：`location.enabled` 控制开关可用；`uploadIntervalMs` 周期采样（静止也上报）；队列上限与退避

## P1（14 项）

- [ ] P1-13 路线起点用 15 分钟内本机定位，否则仓库
- [ ] P1-14 本趟选择自动保存（勾选即保存）+ 任务页"加入本趟配送"勾选
- [ ] P1-15 手动排序：进入时拉取 `task-order` 决定 manualOrder、导航中禁调序、新增"恢复默认排序"
- [ ] P1-16 测试模式专属"⚡ 测试：一键全部取货"；普通模式只保留批量取货（移除常显一键取货）
- [ ] P1-17 扫码交互：自助接单标题/语音/文案、订单号→包裹号、重复扫码提示、蜂鸣/振动、错误码映射、按 packageNo 计数
- [ ] P1-18 新订单提醒：前台 toast/顶部横幅 + 提示音 + 本地通知（后台轮询不可行处注明）
- [ ] P1-19 单包导航入口：按本趟勾选/可派清单，过滤待客服确认与未取货并提示
- [ ] P1-20 任务卡信息：波次分隔条、tier 徽标、历史/次日/优先提示条、待补橙框、空态扫码入口
- [ ] P1-21 未送达：等待定位结果再提交、备注截 300 字、现场照失败提示仍继续暂缓
- [ ] P1-22 离线暂缓队列按规则上限 + `clientAttemptId` 去重
- [ ] P1-23 凭证照片压缩改 1200px / 0.68
- [ ] P1-24 未送达原因文案对齐网页（客人不在/无人应答、电话无人接、地址无法进入、客人要求改时间、其他）
- [ ] P1-25 固定脚夫退出后回固定账号 tab 并提示
- [ ] P1-26 我的页统计口径对齐：已完成订单数、签收凭证数、账号/邮箱行

## P2（4 项）

- [ ] P2-27 三套主题对齐网页色板与 key：classic / bris(浅色珊瑚红+紫) / fresh(薄荷绿白)，兼容旧 key `light`，主题名三语
- [ ] P2-28 凭证弹窗：动态按钮文案（含"需收现金"）、"仅保存照片"、暂缓按钮、包内订单号折叠区
- [ ] P2-29 扫码语音细节：成功先蜂鸣再播报，重复/失败播报各自文案
- [ ] P2-30 补传视觉与空态入口：needsFix 橙色边框；空态"📷 扫码接单/扫码取货"按钮

## 交付核对

- [ ] V-1 shared 单测通过（`:shared:testDebugUnitTest`）
- [ ] V-2 GitHub Actions iOS 构建归档通过
- [ ] V-3 IPA 下载到 `artifacts/BrisCourierNative/2.3.0/`
- [ ] V-4 逐项回填本台账 + 汇报
