package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.google.gson.JsonParser;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class HelperProtocolTest {
    @Test
    void commandsAreJson() {
        assertEquals(JsonParser.parseString("{\"op\":\"add\",\"key\":\"k\"}"), JsonParser.parseString(HelperProtocol.add("k")));
        assertEquals(JsonParser.parseString("{\"op\":\"remove\",\"key\":\"k\"}"), JsonParser.parseString(HelperProtocol.remove("k")));
        assertEquals(JsonParser.parseString("{\"op\":\"disconnect\",\"key\":\"k\"}"), JsonParser.parseString(HelperProtocol.disconnect("k")));
        assertEquals(JsonParser.parseString("{\"op\":\"shutdown\"}"), JsonParser.parseString(HelperProtocol.shutdown()));
    }

    @Test
    void parsesReady() {
        var e = HelperProtocol.parse("{\"event\":\"ready\",\"address\":\"tcX\",\"fullAddress\":\"tcY\"}").orElseThrow();
        assertEquals("ready", e.type());
        assertEquals("tcX", e.fields().get("address"));
        assertEquals("tcY", e.fields().get("fullAddress"));
    }

    @Test
    void toleratesUnknownEventsAndRejectsBad() {
        assertEquals("future", HelperProtocol.parse("{\"event\":\"future\"}").orElseThrow().type());
        assertEquals(Optional.empty(), HelperProtocol.parse("garbage"));
        assertEquals(Optional.empty(), HelperProtocol.parse("[1]"));
        assertEquals(Optional.empty(), HelperProtocol.parse("{\"x\":\"y\"}"));
        assertEquals(Optional.empty(), HelperProtocol.parse("{\"event\":5}"));
        assertEquals(Optional.empty(), HelperProtocol.parse(null));
    }
}
