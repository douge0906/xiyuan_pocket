package icu.wxxydouge.wxxy_pocket

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HapticPulseTest {
    @Test fun offIsSilent() {
        for (graded in listOf(false, true)) {
            assertNull(HapticPulse.forLevel(0, graded))
            assertNull(HapticPulse.forLevel(-1, graded))
        }
    }

    @Test fun gradedPulsesIncreaseInDurationAndAmplitude() {
        val pulses = (1..4).map { HapticPulse.forLevel(it, true)!! }
        for ((weaker, stronger) in pulses.zipWithNext()) {
            assertTrue(weaker.durationMs > 0 && weaker.durationMs < stronger.durationMs)
            assertTrue(weaker.amplitude!! in 1 until stronger.amplitude!!)
        }
        assertEquals(255, pulses.last().amplitude)
        assertEquals(pulses.last(), HapticPulse.forLevel(Int.MAX_VALUE, true))
    }

    @Test fun nonAdjustableMotorGetsOneDefaultPulse() {
        for (level in 1..4) {
            assertEquals(HapticPulse(20, null), HapticPulse.forLevel(level, false))
        }
    }
}
