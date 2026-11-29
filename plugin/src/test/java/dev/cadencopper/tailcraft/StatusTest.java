package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class StatusTest {
    @Test
    void uptimeFormats() {
        assertEquals("9s", Status.uptime(9_000_000_000L));
        assertEquals("4m 5s", Status.uptime(245_000_000_000L));
        assertEquals("3h 12m", Status.uptime((3 * 3600 + 12 * 60 + 7) * 1_000_000_000L));
        assertEquals("2d 3h", Status.uptime((2 * 86400L + 3 * 3600 + 59) * 1_000_000_000L));
    }
}
