package icu.wxxydouge.wxxy_pocket

/** 振幅为空时使用设备默认振幅。档号与 Flutter UiPrefs.hapticChoices 对应。 */
internal data class HapticPulse(val durationMs: Long, val amplitude: Int?) {
    companion object {
        private val binary = HapticPulse(20, null)
        private val levels = listOf(
            HapticPulse(12, 60),
            HapticPulse(18, 120),
            HapticPulse(26, 180),
            HapticPulse(40, 255)
        )

        fun forLevel(level: Int, graded: Boolean): HapticPulse? = when {
            level <= 0 -> null
            !graded -> binary
            else -> levels[(level - 1).coerceAtMost(levels.lastIndex)]
        }
    }
}
