package me.happin.briscourier.shared

/**
 * 共享层数据模型。
 * 约定：布尔属性统一以 is 开头（ObjC/Swift 导出命名稳定，避免 is 前缀推断歧义）；
 * 所有构造参数均为位置/具名明确，Swift 侧只读访问。
 */

/** 统一业务异常：code 供上层分流（URL_ACCESS / SESSION / SUSPENDED / 业务错误 / 网络错误），message 可直接展示。 */
class CourierException(
    val code: String,
    message: String,
    val httpStatus: Int = 0,
    val retryable: Boolean = false,
    val serverCode: String = "",
    val rawBody: String = "",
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
    val isAllowed: Boolean,
    val label: String,
)

class UrlAccessResult(
    val isAllowed: Boolean,
    val stage: String,
    val message: String,
    val isBlocked: Boolean,
)

class FixedSession(
    val isAuthenticated: Boolean,
    val rider: String,
    val account: String,
    val rememberHours: Int,
    val expiresAt: String,
    val code: String,
    val detail: String,
    val isExpired: Boolean,
)

class VerificationConfig(
    val isVerificationRequired: Boolean,
    val isSelfieEnabled: Boolean,
    val isAllowDuplicate: Boolean,
    val pendingLeaseMinutes: Int,
    val activeLeaseHours: Int,
    val fixedRetentionHours: Int,
    val isTestMode: Boolean,
)

class RiderSlot(
    val name: String,
    val isAvailable: Boolean,
    val state: String,
    val isMine: Boolean,
    val remainingSeconds: Int,
    val notice: String,
    val occupiedBy: String = "",
)

class RiderAvailability(
    val riders: List<RiderSlot>,
    val isAllowDuplicate: Boolean,
    val pollSeconds: Int,
)

class VerificationStatus(
    val isFound: Boolean,
    val status: String,
    val riderName: String,
    val expiresAt: String,
    val note: String,
    val id: String = "",
    val rawJson: String = "",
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
    val isCash: Boolean,
    val note: String,
    val isDeferred: Boolean,
    val isRedeliveryReady: Boolean,
    val isPriority: Boolean,
    val timeSlot: String,
    val deliveryMethod: String,
    val createdAt: String,
    val deliveredAt: String,
    val destLat: Double,
    val destLng: Double,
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
}

class DutyInfo(
    val isOnline: Boolean,
    val status: String,
    val note: String,
)

class BundleData(
    val rider: String,
    val ownerId: String,
    val isFixedAccount: Boolean,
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
    val isOk: Boolean,
    val code: String,
    val message: String,
    val rawJson: String,
)