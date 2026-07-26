package com.jasper.aura.core.safety

import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TextRingBufferTest {

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    @Test
    fun appendAccumulates() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hello ", t0)
        buffer.append("world", t0)
        assertEquals("hello world", buffer.snapshot())
        assertEquals(11, buffer.size)
    }

    @Test
    fun theOldestCharactersFallOffTheEnd() {
        val buffer = TextRingBuffer(capacity = 5)
        buffer.append("abcdefgh", t0)
        assertEquals("defgh", buffer.snapshot())
        assertEquals(5, buffer.size)
    }

    @Test
    fun deleteMirrorsBackspace() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hello", t0)
        buffer.deleteLast(2, t0)
        assertEquals("hel", buffer.snapshot())
    }

    @Test
    fun deletingMoreThanIsPresentEmptiesTheBuffer() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hi", t0)
        buffer.deleteLast(99, t0)
        assertTrue(buffer.isEmpty)
        assertEquals("", buffer.snapshot())
    }

    @Test
    fun deletionOverwritesTheVacatedRegion() {
        // Not a guarantee (see the class header), but the part that IS in this class's control
        // must actually happen: a snapshot after a delete must not expose the dropped tail.
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("secretword", t0)
        buffer.deleteLast(6, t0)
        assertEquals("secr", buffer.snapshot())
        // Re-appending must not resurrect the old tail either.
        buffer.append("x", t0)
        assertEquals("secrx", buffer.snapshot())
    }

    @Test
    fun clearEmptiesAndForgetsTheIdleClock() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hello", t0)
        buffer.clear()
        assertTrue(buffer.isEmpty)
        assertEquals("", buffer.snapshot())
        // An empty buffer has no idle deadline to trip.
        assertFalse(buffer.clearIfIdle(t0.plus(Duration.ofHours(1))))
    }

    @Test
    fun idleTtlClearsAfterThirtySeconds() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hello", t0)
        assertFalse(buffer.clearIfIdle(t0.plusSeconds(29)))
        assertEquals("hello", buffer.snapshot())
        assertTrue(buffer.clearIfIdle(t0.plusSeconds(30)))
        assertTrue(buffer.isEmpty)
    }

    @Test
    fun typingResetsTheIdleClock() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hel", t0)
        buffer.append("lo", t0.plusSeconds(25))
        assertFalse(buffer.clearIfIdle(t0.plusSeconds(50)))
        assertTrue(buffer.clearIfIdle(t0.plusSeconds(56)))
    }

    @Test
    fun deletingAlsoResetsTheIdleClock() {
        val buffer = TextRingBuffer(capacity = 16)
        buffer.append("hello", t0)
        buffer.deleteLast(1, t0.plusSeconds(25))
        assertFalse(buffer.clearIfIdle(t0.plusSeconds(50)))
    }

    @Test
    fun theDefaultCapacityMatchesTheIosKeyboard() {
        assertEquals(512, TextRingBuffer.DEFAULT_CAPACITY)
        assertEquals(Duration.ofSeconds(30), TextRingBuffer.DEFAULT_IDLE_TIMEOUT)
    }
}
