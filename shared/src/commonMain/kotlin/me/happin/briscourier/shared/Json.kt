package me.happin.briscourier.shared

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull

internal val JSON = Json {
    ignoreUnknownKeys = true
    isLenient = true
}

internal fun parseJsonObject(text: String): JsonObject? {
    val t = text.trim()
    if (t.isEmpty() || t == "null") return null
    return try {
        JSON.parseToJsonElement(t) as? JsonObject
    } catch (t2: Throwable) {
        null
    }
}

internal fun JsonObject.str(key: String): String = (this[key] as? JsonPrimitive)?.contentOrNull ?: ""

internal fun JsonObject.int(key: String, def: Int = 0): Int = (this[key] as? JsonPrimitive)?.intOrNull ?: def

internal fun JsonObject.long(key: String, def: Long = 0L): Long = (this[key] as? JsonPrimitive)?.longOrNull ?: def

internal fun JsonObject.dbl(key: String, def: Double = 0.0): Double = (this[key] as? JsonPrimitive)?.doubleOrNull ?: def

internal fun JsonObject.bool(key: String, def: Boolean = false): Boolean {
    val p = this[key] as? JsonPrimitive ?: return def
    p.booleanOrNull?.let { return it }
    val c = p.contentOrNull ?: return def
    return c == "1" || c.equals("true", ignoreCase = true)
}

internal fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject

internal fun JsonObject.arr(key: String): JsonArray? = this[key] as? JsonArray

internal fun JsonArray.objects(): List<JsonObject> = this.mapNotNull { it as? JsonObject }

internal fun jsonPrimitiveText(el: Any?): String = when (el) {
    is JsonPrimitive -> el.contentOrNull ?: ""
    null -> ""
    else -> el.toString()
}

/** URL 查询参数编码（RFC 3986 unreserved 之外全部 %XX）。 */
internal fun urlEncode(value: String): String {
    val hex = "0123456789ABCDEF"
    val sb = StringBuilder()
    for (b in value.encodeToByteArray()) {
        val c = b.toInt() and 0xFF
        val ch = c.toChar()
        if (c < 128 && (ch.isLetterOrDigit() || ch == '-' || ch == '_' || ch == '.' || ch == '~')) {
            sb.append(ch)
        } else {
            sb.append('%').append(hex[(c shr 4) and 0xF]).append(hex[c and 0xF])
        }
    }
    return sb.toString()
}