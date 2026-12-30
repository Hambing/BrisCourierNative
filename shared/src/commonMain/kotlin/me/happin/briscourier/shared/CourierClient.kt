package me.happin.briscourier.shared

import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.request.header
import io.ktor.client.request.request
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpMethod
import io.ktor.http.contentType
import kotlinx.coroutines.delay
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.add

/**
 * BRIS 脚夫原生端共享客户端（KMP commonMain）。
 *
 * - 走网关 URL 受控的原生 JSON 握手：POST {origin}/__depoter/url-access/app/start → (challenge/PoW) → pending 轮询 /status → allowed。
 * - Cookie（__depoter_ua_vid / __depoter_ua_pass / bris_courier*）由 [CookieJar] 按 host 保存在宿主 KV（UserDefaults / SharedPreferences），重启不丢。
 * - 业务接口统一 {site}/brisstore/api/courier/…；错误统一抛 [CourierException]（带 code/httpStatus/retryable）。
 */
class CourierClient internal constructor(
    private val storeGet: (String) -> String?,
    private val storePut: (String, String) -> Unit,
    private val userAgent: String,
    engine: HttpClientEngine?,
) {
    constructor(storeGet: (String) -> String?, storePut: (String, String) -> Unit, userAgent: String) :
        this(storeGet, storePut, userAgent, null)

    constructor(storeGet: (String) -> String?, storePut: (String, String) -> Unit) :
        this(storeGet, storePut, DEFAULT_UA, null)

    private val http: HttpClient = if (engine != null) {
        HttpClient(engine) { configure() }
    } else {
        HttpClient(platformEngine()) { configure() }
    }

    private fun io.ktor.client.HttpClientConfig<*>.configure() {
        expectSuccess = false
        install(HttpTimeout) {
            requestTimeoutMillis = 30000
            connectTimeoutMillis = 15000
            socketTimeoutMillis = 30000
        }
    }

    private val jar: CookieJar = CookieJar(storeGet(KEY_COOKIES) ?: "") {
        storePut(KEY_COOKIES, jar.dump())
    }

    var baseUrl: String = storeGet(KEY_SITE) ?: ""
        private set

    val cookieCount: Int get() = jar.dump().length

    fun setSite(url: String) {
        baseUrl = url.trim().trimEnd('/')
        storePut(KEY_SITE, baseUrl)
    }

    fun logoutCookies() {
        jar.clearCourierSession(baseUrl)
    }

    private fun origin(): String {
        val b = baseUrl
        val i = b.indexOf("://")
        if (i < 0) return b
        val slash = b.indexOf('/', i + 3)
        return if (slash < 0) b else b.substring(0, slash)
    }

    private fun resolve(path: String): String {
        if (path.startsWith("http://") || path.startsWith("https://")) return path
        return if (path.startsWith("/__depoter/")) origin() + path
        else baseUrl + (if (path.startsWith("/")) path else "/$path")
    }

    private class RawResponse(
        val status: Int,
        val body: String,
        val guardHeader: String,
        val contentType: String,
    )

    private suspend fun raw(
        method: HttpMethod,
        target: String,
        query: Map<String, String> = emptyMap(),
        jsonBody: String? = null,
    ): RawResponse {
        val base = resolve(target)
        val fullUrl = if (query.isEmpty()) base else base + (if (base.contains('?')) "&" else "?") +
            query.entries.joinToString("&") { urlEncode(it.key) + "=" + urlEncode(it.value) }
        val cookieHeader = jar.headerFor(fullUrl)
        val resp: HttpResponse = try {
            http.request(fullUrl) {
                this.method = method
                header("Accept", "application/json, text/html;q=0.9, */*;q=0.8")
                header("User-Agent", userAgent)
                if (cookieHeader.isNotEmpty()) header("Cookie", cookieHeader)
                if (jsonBody != null) {
                    contentType(ContentType.Application.Json)
                    setBody(jsonBody)
                }
            }
        } catch (t: Throwable) {
            throw CourierException("NETWORK", "网络连接失败，请检查网络后重试", 0, true)
        }
        val bodyText = try {
            resp.bodyAsText()
        } catch (t: Throwable) {
            ""
        }
        val setCookies = resp.headers.getAll("Set-Cookie") ?: emptyList()
        jar.store(fullUrl, setCookies)
        return RawResponse(
            status = resp.status.value,
            body = bodyText,
            guardHeader = resp.headers["X-Depoter-Guard"] ?: "",
            contentType = resp.headers["Content-Type"] ?: "",
        )
    }

    // ───────────────────────── 网关 URL 受控握手 ─────────────────────────

    /**
     * 确保当前站点放行：必要时自动完成 PoW 挑战，进入 pending 后每 pollMs 轮询一次并回调 [onState]，
     * 管理员后台放行后返回 allowed=true（通行 Cookie 已保存在本地）。
     */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun ensureUrlAccess(userName: String, onState: (UrlAccessState) -> Unit): UrlAccessResult {
        if (baseUrl.isBlank()) throw CourierException("NO_SITE", "尚未选择站点", 0, false)
        val cleanLabel = buildLabel(userName)
        var outer = 0
        var lastGuardMsg = ""
        while (true) {
            outer++
            if (outer > 60) throw CourierException("URL_ACCESS_TIMEOUT", "等待授权超时，请重试", 0, true)
            val startBody = buildJsonObject {
                put("path", APP_PROBE_PATH)
                put("label", cleanLabel)
            }.toString()
            val r = raw(HttpMethod.Post, APP_START, jsonBody = startBody)
            val obj = parseJsonObject(r.body)
            if (obj == null) {
                // 非 JSON（通常是 BotDefense HTML 挑战页或网关错误页）
                lastGuardMsg = when {
                    r.guardHeader.startsWith("bot") -> "站点安全校验未通过，请稍后重试"
                    r.status == 404 -> "站点未启用原生握手端点，请确认网关版本"
                    else -> "网关响应异常（${r.status}）"
                }
                onState(UrlAccessState("handshake", "正在连接站点…", "", false, cleanLabel))
                delay(1500)
                continue
            }
            val stage = obj.str("stage")
            val allowed = obj.bool("allowed")
            val ref = obj.str("referenceCode")
            val msg = obj.str("message")
            when {
                stage == "blocked" -> {
                    val code = obj.str("code")
                    val text = if (code == "url_access_blacklisted") "当前网络已被站点限制访问，请切换网络后重试"
                    else msg.ifBlank { "当前网络无法访问该站点" }
                    onState(UrlAccessState("blocked", text, ref, false, cleanLabel))
                    return UrlAccessResult(false, stage, text, true)
                }
                allowed -> {
                    onState(UrlAccessState(stage, "已授权，正在进入…", ref, true, cleanLabel))
                    return UrlAccessResult(true, stage, "", false)
                }
                stage == "challenge" -> {
                    val ch = obj.obj("challenge")
                    val token = ch?.str("token") ?: ""
                    val bits = ch?.int("bits", 16) ?: 16
                    val verifyPath = ch?.str("verifyPath")?.takeIf { it.isNotBlank() } ?: APP_VERIFY
                    onState(UrlAccessState("challenge", "正在进行安全校验，请稍候…", "", false, cleanLabel))
                    if (token.isBlank()) {
                        delay(800)
                        continue
                    }
                    val answer = solvePow(token, bits)
                    if (answer < 0) throw CourierException("BOT_CHALLENGE", "安全校验失败，请重试", 0, true)
                    val vBody = buildJsonObject {
                        put("token", token)
                        put("answer", answer.toString())
                        put("label", cleanLabel)
                        put("path", APP_PROBE_PATH)
                    }.toString()
                    val v = raw(HttpMethod.Post, verifyPath, jsonBody = vBody)
                    val vobj = parseJsonObject(v.body)
                    if (v.status >= 400 || vobj?.bool("ok") != true) {
                        delay(700)
                    }
                    // 校验成功后通行 Cookie 已存；回到最外层 app/start 获取 pending / allowed
                    continue
                }
                stage == "pending" -> {
                    val statusToken = obj.str("statusToken")
                    val pollMs = obj.int("pollMs", 4000).coerceIn(1000, 15000).toLong()
                    onState(UrlAccessState("pending", msg.ifBlank { "等待管理员授权" }, ref, false, cleanLabel))
                    if (statusToken.isBlank()) {
                        delay(pollMs)
                        continue
                    }
                    var polls = 0
                    while (polls < 600) {
                        polls++
                        delay(pollMs)
                        val s = raw(HttpMethod.Get, STATUS_PATH, query = mapOf("token" to statusToken))
                        val sobj = parseJsonObject(s.body) ?: continue
                        if (sobj.bool("ok") && sobj.bool("allowed")) {
                            onState(UrlAccessState("pending", "已授权，正在进入…", sobj.str("referenceCode").ifBlank { ref }, false, cleanLabel))
                            break
                        }
                        val scode = sobj.str("code")
                        if (scode == "invalid_token" || scode == "expired") {
                            onState(UrlAccessState("pending", "授权申请已过期，正在重新申请…", "", false, cleanLabel))
                            break
                        }
                        val rref = sobj.str("referenceCode").ifBlank { ref }
                        onState(UrlAccessState("pending", msg.ifBlank { "等待管理员授权" }, rref, false, cleanLabel))
                    }
                    continue
                }
                stage == "ip_pending" -> {
                    val pollMs = obj.int("pollMs", 5000).coerceIn(1500, 15000).toLong()
                    onState(UrlAccessState("ip_pending", msg.ifBlank { "当前网络等待管理员审批" }, ref, false, cleanLabel))
                    delay(pollMs)
                    continue
                }
                stage.isBlank() -> {
                    // 未预期的 JSON（如 BotDefense challenge_required 或 ok:false）
                    val code = obj.str("code").ifBlank { obj.str("error") }
                    val text = msg.ifBlank { lastGuardMsg.ifBlank { "正在建立连接…" } }
                    if (code == "challenge_required" || code == "bot_challenge_required") {
                        throw CourierException("BOT_CHALLENGE", "站点安全校验未通过：${text}", r.status, true)
                    }
                    if (r.status == 404) throw CourierException("APP_START_MISSING", "站点未启用原生握手端点，请确认网关版本", 404, false)
                    onState(UrlAccessState("handshake", text, "", false, cleanLabel))
                    delay(1500)
                    continue
                }
                else -> {
                    // 已放行但 stage 属于 exempt/disabled/unrestricted/whitelist 等
                    if (allowed) {
                        onState(UrlAccessState(stage, "已放行", ref, true, cleanLabel))
                        return UrlAccessResult(true, stage, "", false)
                    }
                    onState(UrlAccessState("handshake", msg.ifBlank { "正在建立连接…" }, ref, false, cleanLabel))
                    delay(1500)
                }
            }
        }
    }

    // ───────────────────────── 脚夫业务接口 ─────────────────────────

    private suspend fun call(path: String, method: HttpMethod = HttpMethod.Get, body: JsonObject? = null): Pair<Int, JsonObject> {
        val r = raw(method, API_PREFIX + path, jsonBody = body?.toString())
        val obj = parseJsonObject(r.body)
        val guardH = r.guardHeader
        val code = obj?.str("code") ?: obj?.str("error") ?: ""
        if (guardH == "user_access" || guardH == "user_access_challenge" ||
            code == "user_access_pending" || code == "user_access_challenge_required" || code == "user_access_blacklisted"
        ) {
            throw CourierException("URL_ACCESS", "需要网关授权（${code.ifBlank { guardH }}）", r.status, true)
        }
        if (guardH.startsWith("bot") || code == "challenge_required" || code == "bot_challenge_required") {
            throw CourierException("BOT_CHALLENGE", "站点安全校验未通过，请稍后重试", r.status, true)
        }
        if (r.status == 404 && obj == null) {
            throw CourierException("HTTP_404", "接口不存在（404），请确认站点地址", 404, false)
        }
        if (r.status >= 500 && obj == null) {
            throw CourierException("SERVER", "服务器暂时不可用（${r.status}），请稍后重试", r.status, true)
        }
        if (obj == null) {
            throw CourierException("HTTP_${r.status}", "服务器返回异常（${r.status}）", r.status, r.status >= 500)
        }
        return r.status to obj
    }

    private fun fail(status: Int, obj: JsonObject): CourierException {
        val rawCode = obj.str("code").ifBlank { obj.str("error") }
        val rawMsg = obj.str("message").ifBlank { obj.str("detail") }.ifBlank { obj.str("error") }
        val retryable = obj.bool("retryable") || status >= 500
        val rawBody = obj.toString()
        return when (rawCode) {
            "COURIER_NOT_VERIFIED", "RIDER_SESSION_EXPIRED", "COURIER_CREDENTIAL_REQUIRED",
            "FIXED_SESSION_INVALID", "FIXED_REMEMBER_EXPIRED", "SESSION_EXPIRED", "session_expired" ->
                CourierException("SESSION", "登录已失效，请重新登录", status, false, rawCode, rawBody)
            "COURIER_SUSPENDED" -> CourierException("SUSPENDED", "账号已被暂停接单，请联系管理员", status, false, rawCode, rawBody)
            "DUTY_OFFLINE_BLOCKED" -> CourierException("OFFLINE_BLOCKED", "请先上线再接单", status, false, rawCode, rawBody)
            else -> CourierException(
                rawCode.ifBlank { "HTTP_$status" },
                rawMsg.ifBlank { "操作失败（$status）" },
                status,
                retryable,
                rawCode,
                rawBody,
            )
        }
    }

    private fun okOrThrow(status: Int, obj: JsonObject): JsonObject {
        if (!obj.bool("ok")) {
            // 200 但 ok:false 也统一按错误抛出（极少见）
            throw fail(status, obj)
        }
        return obj
    }

    private suspend fun apiGet(path: String, query: Map<String, String> = emptyMap()): JsonObject {
        val target = API_PREFIX + path + (if (query.isEmpty()) "" else "?" + query.entries.joinToString("&") { urlEncode(it.key) + "=" + urlEncode(it.value) })
        // 通过 raw 直连以便复用 cookie/guardH 逻辑
        val r = raw(HttpMethod.Get, target)
        val obj = parseJsonObject(r.body) ?: throw CourierException("HTTP_${r.status}", "服务器返回异常（${r.status}）", r.status, r.status >= 500)
        val guardH = r.guardHeader
        val code = obj.str("code").ifBlank { obj.str("error") }
        if (guardH == "user_access" || guardH == "user_access_challenge" || code.startsWith("user_access")) {
            throw CourierException("URL_ACCESS", "需要网关授权", r.status, true)
        }
        if (guardH.startsWith("bot") || code == "challenge_required" || code == "bot_challenge_required") {
            throw CourierException("BOT_CHALLENGE", "站点安全校验未通过，请稍后重试", r.status, true)
        }
        if (r.status in 200..299 && obj.bool("ok")) return obj
        throw fail(r.status, obj)
    }

    private suspend fun apiPost(path: String, body: JsonObject): JsonObject {
        val (status, obj) = call(path, HttpMethod.Post, body)
        if (status in 200..299 && obj.bool("ok")) return obj
        throw fail(status, obj)
    }

    /** 通用 GET：返回 ok:true 的原始 JSON 文本；业务错误抛 CourierException（rawBody 为服务端原始响应）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun getJson(path: String, query: Map<String, String> = emptyMap()): String =
        apiGet(path, query).toString()

    /** 通用 POST：bodyJson 为 JSON 对象文本；返回 ok:true 的原始 JSON 文本。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun postJson(path: String, bodyJson: String = "{}"): String {
        val body = parseJsonObject(bodyJson) ?: buildJsonObject { }
        val (status, obj) = call(path, HttpMethod.Post, body)
        if (status in 200..299 && obj.bool("ok")) return obj.toString()
        throw fail(status, obj)
    }

    /** 通用 DELETE。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun deleteJson(path: String): String {
        val (status, obj) = call(path, HttpMethod.Delete, null)
        if (status in 200..299 && obj.bool("ok", true)) return obj.toString()
        throw fail(status, obj)
    }

    /** 拉取二进制资源（凭证图片/录音/自拍照）并返回 Base64 字符串。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun getBase64(path: String, query: Map<String, String> = emptyMap()): String {
        val base = resolve(API_PREFIX + path)
        val fullUrl = if (query.isEmpty()) base else base + (if (base.contains('?')) "&" else "?") +
            query.entries.joinToString("&") { urlEncode(it.key) + "=" + urlEncode(it.value) }
        val cookieHeader = jar.headerFor(fullUrl)
        val resp: HttpResponse = try {
            http.request(fullUrl) {
                this.method = HttpMethod.Get
                header("Accept", "*/*")
                header("User-Agent", userAgent)
                if (cookieHeader.isNotEmpty()) header("Cookie", cookieHeader)
            }
        } catch (t: Throwable) {
            throw CourierException("NETWORK", "网络连接失败，请检查网络后重试", 0, true)
        }
        jar.store(fullUrl, resp.headers.getAll("Set-Cookie") ?: emptyList())
        val status = resp.status.value
        if (status !in 200..299) {
            throw CourierException("HTTP_$status", "资源加载失败（$status）", status, status >= 500)
        }
        val bytes: ByteArray = try {
            resp.body<ByteArray>()
        } catch (t: Throwable) {
            throw CourierException("DECODE", "资源解析失败", 0, true)
        }
        return base64Encode(bytes)
    }

    /** 固定账号/会话探测：返回 authenticated / code（不抛业务异常）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun fixedSession(): FixedSession {
        val (status, obj) = call("fixed/session")
        if (status >= 400 || obj.bool("ok") == false) {
            // ok:false 且带 code（如 FIXED_REMEMBER_EXPIRED）按未登录处理，交给界面降级到登录
            val code = obj.str("code").ifBlank { obj.str("error") }
            if (code == "URL_ACCESS" || code.startsWith("user_access")) throw CourierException("URL_ACCESS", "需要网关授权", status, true)
            return FixedSession(
                isAuthenticated = false,
                rider = obj.str("rider"),
                account = obj.str("account"),
                rememberHours = obj.int("rememberHours", 0),
                expiresAt = obj.str("expiresAt"),
                code = code,
                detail = obj.str("detail").ifBlank { obj.str("message") },
                isExpired = obj.bool("expired") || code == "FIXED_REMEMBER_EXPIRED" || code == "FIXED_SESSION_INVALID" || code == "FIXED_COOKIE_MISSING",
            )
        }
        return FixedSession(
            isAuthenticated = obj.bool("authenticated"),
            rider = obj.str("rider"),
            account = obj.str("account"),
            rememberHours = obj.int("rememberHours", 0),
            expiresAt = obj.str("expiresAt"),
            code = obj.str("code"),
            detail = obj.str("detail"),
            isExpired = obj.bool("expired"),
        )
    }

    /** 固定账号登录：account + password。请求体与网页端一致：{account,email,password,deviceToken,deviceLabel}。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun fixedLogin(account: String, password: String, deviceToken: String, deviceLabel: String): FixedSession {
        val clean = account.trim().lowercase()
        val body = buildJsonObject {
            put("account", clean)
            put("email", clean)
            put("password", password)
            put("deviceToken", deviceToken)
            put("deviceLabel", deviceLabel)
        }
        val obj = apiPost("fixed/login", body)
        return FixedSession(
            isAuthenticated = obj.bool("authenticated", obj.bool("ok")),
            rider = obj.str("rider"),
            account = obj.str("account").ifBlank { obj.str("email") }.ifBlank { clean },
            rememberHours = obj.int("rememberHours", 0),
            expiresAt = obj.str("expiresAt"),
            code = "",
            detail = obj.str("detail"),
            isExpired = false,
        )
    }

    @Throws(CourierException::class, CancellationException::class)
    suspend fun verificationConfig(): VerificationConfig {
        val obj = apiGet("verification-config")
        return VerificationConfig(
            isVerificationRequired = obj.bool("verificationRequired", true),
            isSelfieEnabled = obj.bool("selfieEnabled"),
            isAllowDuplicate = obj.bool("allowDuplicateVerification"),
            pendingLeaseMinutes = obj.int("pendingLeaseMinutes", 30),
            activeLeaseHours = obj.int("activeLeaseHours", 12),
            fixedRetentionHours = obj.int("fixedCourierRetentionHours", 0),
            isTestMode = obj.bool("testMode"),
        )
    }

    /** 当前固定账号下的花名列表（available / occupied / self）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun riderAvailability(): RiderAvailability {
        val obj = apiGet("rider-availability")
        val riders = obj.arr("riders")?.objects()?.map { r ->
            RiderSlot(
                name = r.str("name"),
                isAvailable = r.bool("available"),
                state = r.str("state"),
                isMine = r.bool("isSelf"),
                remainingSeconds = r.int("remainingSeconds", 0),
                notice = r.str("notice"),
                occupiedBy = r.str("occupiedBy"),
            )
        } ?: emptyList()
        return RiderAvailability(
            riders = riders,
            isAllowDuplicate = obj.bool("allowDuplicateVerification"),
            pollSeconds = obj.int("pollSeconds", 10).coerceIn(3, 60),
        )
    }

    /** 查询本设备当前的花名核验状态（批准后服务端自动下发 bris_courier）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun verificationStatus(): VerificationStatus {
        val r = raw(HttpMethod.Get, API_PREFIX + "verification")
        val obj = parseJsonObject(r.body) ?: throw CourierException("HTTP_${r.status}", "服务器返回异常（${r.status}）", r.status, r.status >= 500)
        val guardH = r.guardHeader
        if (guardH == "user_access" || guardH == "user_access_challenge") throw CourierException("URL_ACCESS", "需要网关授权", r.status, true)
        if (obj.bool("ok") == false && obj.str("code").isNotBlank()) {
            val code = obj.str("code")
            if (code.startsWith("user_access")) throw CourierException("URL_ACCESS", "需要网关授权", r.status, true)
        }
        // 行对象或 null 或 {ok:true, verification:{...}}
        val row = obj.obj("verification") ?: obj.takeIf { it.str("status").isNotBlank() || it.str("rider_name").isNotBlank() }
            ?: return VerificationStatus(false, obj.str("status"), "", "", obj.str("note"))
        return VerificationStatus(
            isFound = row.str("status").isNotBlank(),
            status = row.str("status"),
            riderName = row.str("rider_name"),
            expiresAt = row.str("expires_at"),
            note = row.str("note"),
            id = row.str("id"),
            rawJson = row.toString(),
        )
    }

    /** 提交花名核验（可选自拍 dataURL）。成功后状态通常为 pending，等待后台批准。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun submitVerification(
        deviceToken: String,
        riderName: String,
        deviceLabel: String,
        photoDataUrl: String,
        force: Boolean,
    ): VerificationStatus {
        val body = buildJsonObject {
            put("owner_id", deviceToken)
            put("device_token", deviceToken)
            put("rider_name", riderName)
            put("device_label", deviceLabel)
            if (photoDataUrl.isNotBlank()) put("photo_data", photoDataUrl)
            if (force) put("force", true)
        }
        val obj = apiPost("verification", body)
        val row = obj.obj("verification") ?: obj
        return VerificationStatus(
            isFound = true,
            status = row.str("status").ifBlank { "pending" },
            riderName = row.str("rider_name").ifBlank { riderName },
            expiresAt = row.str("expires_at"),
            note = row.str("note").ifBlank { obj.str("detail") },
            id = row.str("id"),
            rawJson = row.toString(),
        )
    }

    @Throws(CourierException::class, CancellationException::class)
    suspend fun bundle(): BundleData {
        val obj = apiGet("bundle")
        val byNo = LinkedHashMap<String, CourierOrder>()
        val listItems = ArrayList<CourierOrder>()
        for (o in obj.arr("orders")?.objects() ?: emptyList()) {
            val item = toOrder(o)
            listItems.add(item)
            byNo[item.orderNo] = item
        }
        val orderedNos = obj.obj("taskView")?.arr("orderedOrderNos")
        val ordered = ArrayList<CourierOrder>()
        if (orderedNos != null) {
            val seen = HashSet<String>()
            for (el in orderedNos) {
                val no = jsonPrimitiveText(el)
                val it = byNo[no]
                if (it != null && seen.add(no)) ordered.add(it)
            }
            for (it in listItems) if (seen.add(it.orderNo)) ordered.add(it)
        } else {
            ordered.addAll(listItems)
        }
        val dutyObj = obj.obj("duty")
        val dutyStatus = dutyObj?.str("status")?.takeIf { it.isNotBlank() } ?: "offline"
        val sp = obj.obj("sessionPolicy")
        return BundleData(
            rider = obj.str("rider"),
            ownerId = obj.str("ownerId"),
            isFixedAccount = obj.bool("fixed"),
            serverDate = obj.str("serverDate"),
            fixedRetentionHours = obj.int("fixedRetentionHours"),
            heartbeatSeconds = sp?.int("heartbeatSeconds", 60)?.takeIf { it > 0 } ?: 60,
            refreshSeconds = sp?.int("refreshSeconds", 20)?.takeIf { it > 0 } ?: 20,
            duty = DutyInfo(isOnline = dutyStatus == "online", status = dutyStatus, note = dutyObj?.str("note") ?: ""),
            verificationStatus = obj.obj("verification")?.str("status") ?: "",
            orders = ordered,
            rawJson = obj.toString(),
        )
    }

    private fun toOrder(o: JsonObject): CourierOrder {
        val flags = o.obj("flags")
        val lat = o.dbl("dest_lat", 0.0)
        val lng = o.dbl("dest_lng", 0.0)
        return CourierOrder(
            orderNo = o.str("order_no"),
            packageNo = o.str("package_no"),
            status = o.str("status"),
            customerName = o.str("customer_name"),
            phone = o.str("phone"),
            address = o.str("address"),
            suburb = o.str("dest_suburb"),
            state = o.str("dest_state"),
            postcode = o.str("postcode"),
            payMethod = o.str("pay_method"),
            total = o.dbl("total", 0.0),
            isCash = flags?.bool("cash") == true,
            note = o.str("notes").ifBlank { o.str("customerNote") },
            isDeferred = o.bool("deferred"),
            isRedeliveryReady = o.bool("redeliveryReady"),
            isPriority = flags?.bool("priority") == true,
            timeSlot = o.str("time_slot"),
            deliveryMethod = o.str("delivery_method"),
            createdAt = o.str("created_at"),
            deliveredAt = o.str("delivered_at"),
            destLat = lat,
            destLng = lng,
            deliveryDate = o.str("deliveryDate"),
        )
    }

    @Throws(CourierException::class, CancellationException::class)
    suspend fun heartbeat(): OpResult {
        val (status, obj) = call("session/heartbeat", HttpMethod.Post, buildJsonObject { })
        if (status in 200..299 && obj.bool("ok", true)) return OpResult(true, "", obj.str("message"), obj.toString())
        throw fail(status, obj)
    }

    @Throws(CourierException::class, CancellationException::class)
    suspend fun dutyOn(): OpResult = postOp("duty/on", buildJsonObject { })

    @Throws(CourierException::class, CancellationException::class)
    suspend fun dutyOff(): OpResult = postOp("duty/off", buildJsonObject { })

    @Throws(CourierException::class, CancellationException::class)
    suspend fun logout(): OpResult = postOp("logout", buildJsonObject { })

    @Throws(CourierException::class, CancellationException::class)
    suspend fun resetIdentity(): OpResult = postOp("identity/reset", buildJsonObject { })

    /** 取货：已知 orderNo + packageNo。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun pickup(orderNo: String, packageNo: String): OpResult {
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (packageNo.isNotBlank()) put("packageNo", packageNo)
        }
        return postOp("order/pickup", body)
    }

    /** 取货：扫码内容（包裹条码/订单号均可，服务端兼容 SO 开头订单号与实际扫出格式）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun pickupByCode(scanned: String): OpResult {
        val body = buildJsonObject { put("packageNo", scanned.trim()) }
        return postOp("package/pickup", body)
    }

    /** 取货命令：有包裹号用 packageNo（整包取货/一键取货），否则用 orderNo。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun pickupCommand(packageNo: String, orderNo: String): OpResult {
        val body = buildJsonObject {
            if (packageNo.isNotBlank()) put("packageNo", packageNo) else put("orderNo", orderNo)
        }
        return postOp("order/pickup", body)
    }

    /** 批量取货：orders 为订单号列表。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun pickupBatch(orderNos: List<String>): OpResult {
        val body = buildJsonObject {
            putJsonArray("orders") { orderNos.forEach { add(it) } }
        }
        return postOp("order/pickup-batch", body)
    }

    @Throws(CourierException::class, CancellationException::class)
    suspend fun arrive(
        orderNo: String,
        hasLocation: Boolean,
        lat: Double,
        lng: Double,
        accuracy: Double,
    ): OpResult {
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (hasLocation) {
                put("lat", lat)
                put("lng", lng)
                if (accuracy > 0) put("accuracy", accuracy)
            }
        }
        return postOp("order/arrived", body)
    }

    /**
     * 送达：handover ∈ face|door|mailbox|other；现金单必须传 cashPhotos（否则服务端 409 CASH_PROOF_REQUIRED）。
     * 照片为 data:image/jpeg;base64,... 字符串（单张 ≤3MB）。
     */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun deliverPackage(
        orderNo: String,
        packageNo: String,
        handover: String,
        note: String,
        deliveryPhotos: List<String>,
        cashPhotos: List<String>,
    ): OpResult {
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (packageNo.isNotBlank()) put("packageNo", packageNo)
            put("handover", handover)
            put("note", note)
            putJsonArray("deliveryPhotos") { deliveryPhotos.forEach { add(it) } }
            putJsonArray("cashPhotos") { cashPhotos.forEach { add(it) } }
        }
        return postOp("order/deliver-package", body)
    }

    /**
     * 未送达/暂缓：reason ∈ customer_absent|phone_unreachable|no_access|reschedule|other；
     * 有定位时传 hasLocation=true + lat/lng/accuracy。
     */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun undeliver(
        orderNo: String,
        packageNo: String,
        reason: String,
        note: String,
        hasLocation: Boolean,
        lat: Double,
        lng: Double,
        accuracy: Double,
    ): OpResult {
        val attemptId = randomUuid()
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (packageNo.isNotBlank()) put("packageNo", packageNo)
            put("reason", reason)
            put("note", note)
            put("clientAttemptId", attemptId)
            if (hasLocation) {
                put("lat", lat)
                put("lng", lng)
                put("accuracy", accuracy)
            }
        }
        return postOp("order/undelivered", body)
    }

    /** 整包原子暂缓：POST package/undelivered（同包多单一起，幂等键 clientAttemptId，可选现场照 proofId 与定位）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun undeliverPackage(
        orderNo: String,
        packageNo: String,
        reason: String,
        note: String,
        hasLocation: Boolean,
        lat: Double,
        lng: Double,
        accuracy: Double,
        photoProofId: String,
        clientAttemptId: String,
    ): OpResult {
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (packageNo.isNotBlank()) put("packageNo", packageNo)
            put("reason", reason)
            put("note", note)
            put("clientAttemptId", clientAttemptId.ifBlank { randomUuid() })
            if (hasLocation) {
                put("lat", lat)
                put("lng", lng)
                if (accuracy > 0) put("accuracy", accuracy)
            }
            if (photoProofId.isNotBlank()) put("photoProofId", photoProofId)
        }
        return postOp("package/undelivered", body)
    }

    /** 单张凭证上传（未送达现场照用 kind=attempt；送达用 deliver-package 一次提交）。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun uploadProof(orderNo: String, packageNo: String, data: String, note: String, kind: String): OpResult {
        val body = buildJsonObject {
            put("orderNo", orderNo)
            if (packageNo.isNotBlank()) put("packageNo", packageNo)
            put("data", data)
            put("note", note)
            put("kind", kind)
        }
        return postOp("proof", body)
    }

    /** 通用原始 GET：用于 rules、nav 系列、traffic 系列、customer-locations、arrival-notice 等自带业务信封的接口。2xx 返回原始 JSON 文本，非 2xx 抛 CourierException。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun getRaw(path: String, query: Map<String, String>): String {
        val r = raw(HttpMethod.Get, path, query = query)
        return rawBody(r)
    }

    /** 通用原始 POST（JSON 文本入参）：用于 nav 系列、traffic/plan、arrival-notice 等。2xx 返回原始 JSON 文本。 */
    @Throws(CourierException::class, CancellationException::class)
    suspend fun postRaw(path: String, bodyJson: String): String {
        val r = raw(HttpMethod.Post, path, jsonBody = bodyJson)
        return rawBody(r)
    }

    private fun rawBody(r: RawResponse): String {
        if (r.status in 200..299) return r.body
        val obj = parseJsonObject(r.body)
        if (r.status == 401 || obj == null) throw fail(r.status, obj ?: JsonObject(emptyMap()))
        throw fail(r.status, obj)
    }

    private suspend fun postOp(path: String, body: JsonObject): OpResult {
        val (status, obj) = call(path, HttpMethod.Post, body)
        if (status in 200..299 && obj.bool("ok")) {
            return OpResult(
                isOk = true,
                code = "",
                message = obj.str("message").ifBlank { obj.str("detail") },
                rawJson = obj.toString(),
            )
        }
        throw fail(status, obj)
    }

    fun close() {
        try {
            http.close()
        } catch (_: Throwable) {
        }
    }

    private fun buildLabel(userName: String): String {
        val u = userName.trim().replace('\n', ' ').take(24)
        return if (u.isBlank()) "脚夫原生iOS" else "脚夫原生iOS-${u}"
    }

    private fun base64Encode(bytes: ByteArray): String {
        val table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        val sb = StringBuilder((bytes.size + 2) / 3 * 4)
        var i = 0
        while (i < bytes.size) {
            val b0 = bytes[i].toInt() and 0xFF
            val b1 = if (i + 1 < bytes.size) bytes[i + 1].toInt() and 0xFF else -1
            val b2 = if (i + 2 < bytes.size) bytes[i + 2].toInt() and 0xFF else -1
            sb.append(table[b0 shr 2])
            sb.append(table[((b0 and 0x03) shl 4) or (if (b1 >= 0) b1 shr 4 else 0)])
            sb.append(if (b1 >= 0) table[((b1 and 0x0F) shl 2) or (if (b2 >= 0) b2 shr 6 else 0)] else '=')
            sb.append(if (b2 >= 0) table[b2 and 0x3F] else '=')
            i += 3
        }
        return sb.toString()
    }

    private fun randomUuid(): String {
        val alphabet = "0123456789abcdef"
        val sb = StringBuilder()
        for (i in 0 until 32) {
            if (i == 8 || i == 12 || i == 16 || i == 20) sb.append('-')
            sb.append(alphabet[kotlin.random.Random.nextInt(16)])
        }
        return sb.toString()
    }

    companion object {
        const val APP_START = "/__depoter/url-access/app/start"
        const val APP_VERIFY = "/__depoter/url-access/app/verify"
        const val STATUS_PATH = "/__depoter/url-access/status"
        const val APP_PROBE_PATH = "/brisstore/api/courier/bundle"
        const val API_PREFIX = "/brisstore/api/courier/"
        const val DEFAULT_UA = "BRIS-CourierApp/2.1.0 (BRISNative iOS)"
        const val KEY_COOKIES = "bris_courier_cookies"
        const val KEY_SITE = "bris_courier_site"
    }
}