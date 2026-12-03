package ru.deskus.messenger

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DeskusTest {
    @Test
    fun recognizesDeskusPush() {
        assertTrue(Deskus.isDeskusPush(mapOf("deskus" to "1", "deskus_ticket" to "T-1042")))
    }

    @Test
    fun ignoresForeignPush() {
        assertFalse(Deskus.isDeskusPush(mapOf("promo" to "1")))
        assertFalse(Deskus.isDeskusPush(emptyMap()))
    }
}
