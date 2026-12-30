package me.happin.briscourier.shared

import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.darwin.Darwin

actual fun platformName(): String = "iOS"

internal actual fun platformEngine(): HttpClientEngine = Darwin.create()