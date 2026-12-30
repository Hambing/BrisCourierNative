package me.happin.briscourier.shared

import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.android.Android

actual fun platformName(): String = "Android ${android.os.Build.VERSION.SDK_INT}"

internal actual fun platformEngine(): HttpClientEngine = Android.create()