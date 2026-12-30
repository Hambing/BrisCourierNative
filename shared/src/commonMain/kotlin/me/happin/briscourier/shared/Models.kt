package me.happin.briscourier.shared

/** 统一业务异常：code 供上层分流（URL_ACCESS / 鉴权过期 / 业务错误 / 网络错误），message 可直接展示。 */
class CourierException(
    val code: String,
    message: String,
    val httpStatus: Int = 0,
    val retryable: Boolean = false,
) : Exception(message)

class SiteOption(val siteId: String, val label: String, val baseUrl: String)

/** 站点列表：ciggy 为生产，其余为测试1/测试2。 */
object Sites {
    val all: List<SiteOption> = listOf(
        SiteOption("ciggy", "生产", "https://bris.ciggyrepublic01.com"),
        SiteOption("happin", "测试1", "https://bris.happin.me"),
        SiteOption("one2free", "测试2", "https://bris.one2free.top"),
    )
}

/** 网关 URL 受控等待授权页的状态回调载荷。 */
class UrlAccessState(
    val stage: String,
    val message: String,
    val referenceCode: String,
    val allowed: Boolean,
    val label: String,
)

class UrlAccessResult(
    val allowed: Boolean,
    val stage: String,
    val message: String,
    val blocked: Boolean,
)

class FixedSession(
    val authenticated: Boolean,
    val rider: String,
    val account: String,
    val rememberHours: Int,
    val expiresAt: String,
    val code: String,
    val detail: String,
    val expired: Boolean,
)

class VerificationConfig(
    val verificationRequired: Boolean,
    val selfieEnabled: Boolean,
    val allowDuplicate: Boolean,
    val pendingLeaseMinutes: Int,
    val activeLeaseHours: Int,
    val fixedRetentionHours: Int,
    val testMode: Boolean,
)

class RiderSlot(
    val name: String,
    val available: Boolean,
    val state: String,
    val mine: Boolean,
    val remainingSeconds: Int,
    val notice: String,
)

class RiderAvailability(
    val riders: List<RiderSlot>,
    val allowDuplicate: Boolean,
    val pollSeconds: Int,
)

class VerificationStatus(
    val found: Boolean,
    val status: String,
    val riderName: String,
    val expiresAt: String,
    val note: String,
)

class CourierOrder(
    val orderNo: String,
    val packageNo: String,
    val status: String,
    val customerName: String,
    val phone: String,
    val address: String,
    val suburb: String,
    val state: String,
    val postcode: String,
    val payMethod: String,
    val total: Double,
    val cash: Boolean,
    val note: String,
    val deferred: Boolean,
    val redeliveryReady: Boolean,
    val priority: Boolean,
    val timeSlot: String,
    val deliveryMethod: String,
    val createdAt: String,
    val deliveredAt: String,
    val destLat: Double,
    val destLng: Double,
    val hasCoord: Boolean,
    val deliveryDate: String,
) {
    val fullAddress: String
        get() {
            val tail = listOf(suburb, state, postcode).filter { it.isNotBlank() }.joinToString(" ")
            return when {
                address.isNotBlank() && tail.isNotBlank() -> "$address, $tail"
                address.isNotBlank() -> address
                else -> tail
            }
        }

    /** out_delivery / assigned / delivered / completed 等，供界面着色与可用操作判断。 */
}

class DutyInfo(
    val online: Boolean,
    val status: String,
    val note: String,
)

class BundleData(
    val rider: String,
    val ownerId: String,
    val fixedAccount: Boolean,
    val serverDate: String,
    val fixedRetentionHours: Int,
    val heartbeatSeconds: Int,
    val refreshSeconds: Int,
    val duty: DutyInfo,
    val verificationStatus: String,
    val orders: List<CourierOrder>,
    val rawJson: String,
)

class OpResult(
    val ok: Boolean,
    val code: String,
    val message: String,
    val rawJson: String,
)