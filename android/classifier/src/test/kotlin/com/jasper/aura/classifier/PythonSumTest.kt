package com.jasper.aura.classifier

import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Python's `sum()` is Neumaier-compensated for floats (CPython >= 3.12, gh-100425) and
 * `nb._softmax` uses it for the softmax denominator. A naive accumulation loop is off by
 * one ulp on real inputs from this model — inside the fixture tolerance, so pass/fail
 * cannot see it. These pin the compensated form.
 */
class PythonSumTest {

    @Test
    fun compensatedSummationDiffersFromNaiveOnRealSoftmaxInputs() {
        // The exact exp() values for fixture case `two_chars` ("ok"), in class order.
        val e = doubleArrayOf(1.0, 0.11498564825027625, 0.12210444257939566)

        var naive = 0.0
        for (v in e) naive += v

        assertEquals(1.2370900908296718, naive, "naive accumulation")
        assertEquals(1.237090090829672, auraPythonSum(e), "Python sum() / Neumaier")
        assertTrue(naive != auraPythonSum(e), "the two must actually differ, or this test is vacuous")
    }

    @Test
    fun compensationRecoversTheClassicCancellationCase() {
        // 1 + 1e100 + 1 - 1e100: naive gives 0.0, compensated gives 2.0.
        val v = doubleArrayOf(1.0, 1e100, 1.0, -1e100)
        var naive = 0.0
        for (x in v) naive += x
        assertEquals(0.0, naive)
        assertEquals(2.0, auraPythonSum(v))
    }

    @Test
    fun agreesWithNaiveWhereNoCompensationIsNeeded() {
        assertEquals(0.0, auraPythonSum(doubleArrayOf()))
        assertEquals(6.0, auraPythonSum(doubleArrayOf(1.0, 2.0, 3.0)))
        assertEquals(1.0, auraPythonSum(doubleArrayOf(1.0)))
    }
}
