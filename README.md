# BrisCourierNative（BRIS 脚夫端纯原生 App）

目标：用 **Kotlin Multiplatform 共享业务层 + Android Jetpack Compose + iOS SwiftUI 原生界面** 重写脚夫端，替代当前 Capacitor/WebView 壳（`BrisCourierApp`），根治远程 H5 白屏问题。

当前进度：**阶段 0（接口契约与前置核对）已完成，等待评审后进入阶段 1（Android 原生 MVP）**。

## 文档

| 文档 | 内容 |
|---|---|
| [docs/01-api-contract.md](docs/01-api-contract.md) | 51 个 `/api/courier/*` 路径（58 个方法+路径）契约：鉴权分层、Cookie 体系、统一错误体、请求/响应要点、错误码、待实测字段 |
| [docs/02-page-feature-flow.md](docs/02-page-feature-flow.md) | H5 页面结构、关键业务流程、原生页面映射、H5→原生能力平迁清单、多语言/主题、MVP 拆分 |
| [docs/03-native-integration-checks.md](docs/03-native-integration-checks.md) | 三项前置核对：JSON 纯度与网关拦截契约、URL 受控原生接入方案（A 复刻 / B 网关补 JSON 端点）、导航服务端边界、统一请求约定、待拍板事项 |

## 前置验证（已完成）

- KMP 链路验证在 `BrisCourierApp` 仓库 `spike/kmp` 分支 `kmp-spike/`：GitHub Actions（公开仓库，macos-latest + ubuntu-latest）跑通 Android APK 与 iOS unsigned IPA；版本组合 Kotlin 2.5.0 / Gradle 8.14.9 / AGP 8.13.2 / Ktor 3.6.3 / coroutines 1.11.0。
- 实测结论：macOS runner 存在排队容量抖动（首次 15 分钟未分配到机器），iOS 构建耗时需按“排队 0–15 分钟 + 执行 4–10 分钟”预留。

## 目录约定（阶段 1 起）

- `shared/`：KMP 共享层（网络、DTO、会话/Cookie、离线队列、状态机；不放 UI）
- `androidApp/`：Android Jetpack Compose 客户端
- `iosApp/`：iOS SwiftUI 客户端（XcodeGen 生成工程）
- `docs/`：设计与契约文档

Git 备份：本地 `F:\git\BrisCourierNative.git`