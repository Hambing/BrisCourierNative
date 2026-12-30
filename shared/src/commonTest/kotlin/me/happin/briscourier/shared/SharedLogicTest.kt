package me.happin.briscourier.shared

import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SharedLogicTest {
    @Test
    fun fnv1a32MatchesKnownVector() {
        // FNV-1a 32 位标准测试向量
        assertEquals(0xe40c292cL, fnv1a32("a").toLong())
        assertEquals(0xbf9cf968L, fnv1a32("foobar").toLong())
    }

    @Test
    fun powSolvesAndVerifies() {
        val token = "eyJ0IjoxNzAwMDAwMDAwfQ==.abcdef123456"
        for (bits in intArrayOf(4, 8, 12)) {
            val answer = solvePow(token, bits)
            assertTrue(answer >= 0, "should find answer for bits=$bits")
            assertTrue(verifyPow(token, answer, bits))
            assertFalse(verifyPow(token, -1L, bits))
            assertFalse(verifyPow(token, 100_000_001L, bits))
        }
    }

    @Test
    fun cookieJarStoresHostScopedAndSplitsCombined() {
        var dump = ""
        val jar = CookieJar("") { dump = "changed" }
        jar.store(
            "https://bris.example.com/brisstore/api/courier/app/start",
            listOf(
                "__depoter_ua_vid=vid123; Path=/; HttpOnly, __depoter_ua_pass=pass456; Path=/; Max-Age=86400",
                "bris_courier=sess789; Path=/",
            ),
        )
        val header = jar.headerFor("https://bris.example.com/brisstore/api/courier/bundle")
        assertTrue(header.contains("__depoter_ua_vid=vid123"))
        assertTrue(header.contains("__depoter_ua_pass=pass456"))
        assertTrue(header.contains("bris_courier=sess789"))
        // 其他 host 不携带
        assertEquals("", jar.headerFor("https://other.example.com/x"))
        // Max-Age<=0 删除
        jar.store("https://bris.example.com/", listOf("bris_courier=; Path=/; Max-Age=0"))
        assertFalse(jar.headerFor("https://bris.example.com/").contains("bris_courier="))
        // 序列化后恢复
        val restored = CookieJar(jar.dump()) {}
        assertTrue(restored.headerFor("https://bris.example.com/").contains("__depoter_ua_vid=vid123"))
        // 清理会话 Cookie 保留网关 Cookie
        restored.clearCourierSession("https://bris.example.com")
        val after = restored.headerFor("https://bris.example.com/")
        assertTrue(after.contains("__depoter_ua_vid=vid123"))
        assertFalse(after.contains("bris_courier="))
    }

    @Test
    fun parseHelpersReadJsonValues() {
        val obj = parseJsonObject("""{"ok":true,"rider":"阿明","total":12.5,"count":3,"flags":{"cash":true},"list":[{"a":1}]}""")!!
        assertTrue(obj.bool("ok"))
        assertEquals("阿明", obj.str("rider"))
        assertEquals(12.5, obj.dbl("total"))
        assertEquals(3, obj.int("count"))
        assertTrue(obj.obj("flags")!!.bool("cash"))
        assertEquals(1, obj.arr("list")!!.objects().size)
        assertEquals("a b%2Fc", urlEncode("a b/c").replace("%20", " "))
    }

    @Test
    fun jsonRoundTrip() {
        val s = buildJsonObject { put("k", "v") }.toString()
        assertEquals("""{"k":"v"}""", s)
    }
}