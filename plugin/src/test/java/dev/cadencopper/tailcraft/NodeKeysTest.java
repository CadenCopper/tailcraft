package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.Optional;
import org.junit.jupiter.api.Test;

class NodeKeysTest {
    @Test
    void normalizesCaseAndSpaces() {
        assertEquals(Optional.of("nodekey:" + "ab".repeat(32)),
                NodeKeys.normalize("  NODEKEY:" + "AB".repeat(32) + " "));
    }

    @Test
    void rejectsBadKeys() {
        assertEquals(Optional.empty(), NodeKeys.normalize("nodekey:" + "a".repeat(63)));
        assertEquals(Optional.empty(), NodeKeys.normalize("a".repeat(64)));
        assertEquals(Optional.empty(), NodeKeys.normalize("nodekey:" + "g".repeat(64)));
        assertEquals(Optional.empty(), NodeKeys.normalize(null));
    }
}
