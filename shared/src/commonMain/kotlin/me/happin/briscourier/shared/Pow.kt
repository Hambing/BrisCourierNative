package me.happin.briscourier.shared

/**
 * 网关 Bot/URL 受控挑战的工作量证明（与 Depoter.Gateway BotChallengeService.Fnv1a32 完全一致）：
 * FNV-1a 32 位（UTF-8 字节），对 "token:answer" 求哈希，要求低 bits 位为 0；answer ∈ [0, 100000000]。
 */
internal fun fnv1a32(text: String): UInt {
    var hash = 2166136261u
    for (b in text.encodeToByteArray()) {
        hash = hash xor (b.toInt() and 0xFF).toUInt()
        hash *= 16777619u
    }
    return hash
}

/** 求解挑战答案；未找到返回 -1。 */
fun solvePow(token: String, bits: Int): Long {
    val b = bits.coerceIn(4, 20)
    val mask = (1u shl b) - 1u
    val prefix = "$token:"
    var answer = 0L
    while (answer <= 100_000_000L) {
        if ((fnv1a32(prefix + answer) and mask) == 0u) return answer
        answer++
    }
    return -1L
}

/** 校验答案是否满足难度要求（与服务端判定一致，供单测/自检）。 */
fun verifyPow(token: String, answer: Long, bits: Int): Boolean {
    if (answer < 0 || answer > 100_000_000L) return false
    val b = bits.coerceIn(4, 20)
    val mask = (1u shl b) - 1u
    return (fnv1a32("$token:$answer") and mask) == 0u
}