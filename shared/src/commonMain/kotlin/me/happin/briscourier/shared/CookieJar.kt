package me.happin.briscourier.shared

import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * 轻量持久 CookieJar：按 host 保存 name=value（网关 __depoter_ua_vid / __depoter_ua_pass 与脚夫会话 bris_courier* 都在这里），
 * 通过 JSON 字符串交给宿主持久化（iOS UserDefaults / Android SharedPreferences）。
 */
internal class CookieJar(initial: String, private val onChange: () -> Unit) {
    private val values = LinkedHashMap<String, String>()

    init {
        val obj = parseJsonObject(initial)
        if (obj != null) {
            for ((k, v) in obj) values[k] = jsonPrimitiveText(v)
        }
    }

    fun dump(): String = buildJsonObject { for ((k, v) in values) put(k, v) }.toString()

    fun headerFor(url: String): String {
        val host = hostOf(url)
        if (host.isEmpty()) return ""
        val hosts = hostCandidates(host)
        val out = ArrayList<String>()
        for (h in hosts) {
            for ((k, v) in values) {
                val sep = k.indexOf(SEP)
                if (sep <= 0) continue
                if (k.substring(0, sep) == h) out.add(k.substring(sep + 1) + "=" + v)
            }
        }
        return out.joinToString("; ")
    }

    fun hasCookie(url: String, name: String): Boolean = values.containsKey(hostOf(url) + SEP + name)

    /** 清除脚夫会话类 Cookie（登出/换人），保留网关访客与通行 Cookie。 */
    fun clearCourierSession(url: String) {
        val host = hostOf(url)
        val removed = values.keys.filter { k ->
            k.startsWith(host + SEP) && k.substringAfter(SEP).startsWith("bris_courier")
        }
        if (removed.isEmpty()) return
        for (k in removed) values.remove(k)
        onChange()
    }

    fun store(url: String, setCookieHeaders: List<String>) {
        val host = hostOf(url)
        if (host.isEmpty() || setCookieHeaders.isEmpty()) return
        var changed = false
        for (raw in setCookieHeaders.flatMap { splitCombined(it) }) {
            val first = raw.substringBefore(';').trim()
            val eq = first.indexOf('=')
            if (eq <= 0) continue
            val name = first.substring(0, eq).trim()
            val value = first.substring(eq + 1).trim()
            if (name.isEmpty()) continue
            var expired = value.isEmpty()
            for (attr in raw.split(';').drop(1)) {
                val a = attr.trim()
                val idx = a.indexOf('=')
                val k = (if (idx >= 0) a.substring(0, idx) else a).trim().lowercase()
                val v = if (idx >= 0) a.substring(idx + 1).trim() else ""
                if (k == "max-age") {
                    val secs = v.toLongOrNull()
                    if (secs != null && secs <= 0) expired = true
                }
            }
            val key = host + SEP + name
            if (expired) {
                if (values.remove(key) != null) changed = true
            } else if (values[key] != value) {
                values[key] = value
                changed = true
            }
        }
        if (changed) onChange()
    }

    private fun hostOf(url: String): String {
        val i = url.indexOf("://")
        val start = if (i >= 0) i + 3 else 0
        val slash = url.indexOf('/', start)
        val end = if (slash < 0) url.length else slash
        return url.substring(start, end).substringBefore(':').lowercase()
    }

    private fun hostCandidates(host: String): List<String> {
        val parts = host.split('.')
        val out = ArrayList<String>()
        out.add(host)
        for (i in 1 until parts.size - 1) out.add(parts.subList(i, parts.size).joinToString("."))
        return out
    }

    private fun splitCombined(value: String): List<String> =
        value.split(Regex(",(?=\\s*[A-Za-z0-9_\\-]+=)")).map { it.trim() }.filter { it.isNotEmpty() }

    companion object {
        private const val SEP = "\u001f"
    }
}