package me.happin.briscourier.shared

import io.ktor.client.engine.HttpClientEngine

/** 平台名称（用于日志/诊断）。 */
expect fun platformName(): String

/** 各平台 Ktor 引擎：Android 用 Android 引擎，iOS 用 Darwin 引擎。 */
internal expect fun platformEngine(): HttpClientEngine