package ru.deskus.messenger

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Пакеты Engine.IO v4 / socket.io v5 и события разговора. */
class EngineIoTest {
    @Test
    fun decodesOpen() {
        val packet = EngineIo.decode("""0{"sid":"abc","upgrades":[],"pingInterval":25000,"pingTimeout":20000,"maxPayload":1000000}""")
        assertEquals(EngineIo.Packet.Open("abc", 25_000, 20_000), packet)
    }

    @Test
    fun decodesPingCloseAndConnect() {
        assertEquals(EngineIo.Packet.Ping, EngineIo.decode("2"))
        assertEquals(EngineIo.Packet.Pong, EngineIo.decode("3"))
        assertEquals(EngineIo.Packet.Close, EngineIo.decode("1"))
        assertEquals(EngineIo.Packet.Connected("xyz"), EngineIo.decode("""40{"sid":"xyz"}"""))
        assertEquals(EngineIo.Packet.Disconnected, EngineIo.decode("41"))
    }

    @Test
    fun decodesConnectError() {
        assertEquals(EngineIo.Packet.ConnectError("Unauthorized"), EngineIo.decode("""44{"message":"Unauthorized"}"""))
    }

    @Test
    fun decodesEventsWithPayloadAckAndNamespace() {
        val event = EngineIo.decode("""42["message.created",{"id":"m1"}]""") as EngineIo.Packet.Event
        assertEquals("message.created", event.name)
        assertEquals("m1", (event.payload as JSONObject).getString("id"))

        val withAck = EngineIo.decode("""4212["ready",{"ok":true}]""") as EngineIo.Packet.Event
        assertEquals("ready", withAck.name)

        val rootNsp = EngineIo.decode("""42/,["ticket.closed"]""") as EngineIo.Packet.Event
        assertEquals("ticket.closed", rootNsp.name)
        assertNull(rootNsp.payload)

        assertTrue(EngineIo.decode("""42/admin,["x"]""") is EngineIo.Packet.Other)
        assertTrue(EngineIo.decode("42не json") is EngineIo.Packet.Other)
        assertTrue(EngineIo.decode("") is EngineIo.Packet.Other)
    }

    @Test
    fun encodesClientPackets() {
        val connect = EngineIo.connect(JSONObject().put("widgetId", "w").put("sessionId", "s"))
        assertTrue(connect.startsWith("40{"))
        val auth = JSONObject(connect.substring(2))
        assertEquals("w", auth.getString("widgetId"))
        assertEquals("s", auth.getString("sessionId"))
        assertEquals("3", EngineIo.PONG)
        assertEquals("""42["hello",{"a":1}]""", EngineIo.event("hello", JSONObject().put("a", 1)))
        assertEquals("""42["bye"]""", EngineIo.event("bye", null))
    }

    @Test
    fun buildsSocketUrl() {
        assertEquals("wss://app.deskus.ru/socket.io/?EIO=4&transport=websocket", EngineIo.socketUrl("https://app.deskus.ru"))
        assertEquals("ws://10.0.2.2:3002/socket.io/?EIO=4&transport=websocket", EngineIo.socketUrl("http://10.0.2.2:3002/"))
        assertEquals("wss://rt.test/socket.io/?EIO=4&transport=websocket", EngineIo.socketUrl("wss://rt.test/socket.io"))
    }

    @Test
    fun mapsChatEvents() {
        assertEquals(DeskusChatEvent.Changed("message.created"), EngineIo.chatEvent("message.created", JSONObject()))
        assertEquals(DeskusChatEvent.Changed("ready"), EngineIo.chatEvent("ready", null))
        assertNull(EngineIo.chatEvent("call:offer", null))

        assertEquals(DeskusChatEvent.Reaction("m1", "👍"), EngineIo.chatEvent("message.reaction", JSONObject("""{"id":"m1","reaction":"👍"}""")))
        assertEquals(DeskusChatEvent.Reaction("m1", null), EngineIo.chatEvent("message.reaction", JSONObject("""{"id":"m1","reaction":null}""")))
        assertNull(EngineIo.chatEvent("message.reaction", JSONObject("""{"reaction":"👍"}""")))

        val ai = EngineIo.chatEvent(
            "operator.typing",
            JSONObject("""{"active":true,"author":{"name":"Нейтрон","ai":true,"avatar":"//evil.test/a.png"},"hold_ms":500000}"""),
        ) as DeskusChatEvent.Typing
        assertTrue(ai.active)
        assertEquals("Нейтрон", ai.author?.name)
        assertNull("протокол-относительный адрес не принимаем", ai.author?.avatar)
        assertEquals(120_000L, ai.holdMs)

        val operator = EngineIo.chatEvent("operator.typing", JSONObject("""{"active":true,"author":{"name":"Анна"}}""")) as DeskusChatEvent.Typing
        assertNull("у оператора имя не из события — из разговора", operator.author)
        assertEquals(3_500L, operator.holdMs)
    }
}
