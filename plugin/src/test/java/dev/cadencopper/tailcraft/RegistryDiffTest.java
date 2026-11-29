package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import java.time.Instant;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class RegistryDiffTest {
    private static final UUID A = UUID.randomUUID(), B = UUID.randomUUID();

    private static Friend f(String name, UUID u, String key) {
        return new Friend(name, u, key, Instant.EPOCH, "t");
    }

    @Test
    void keyRotationDoesNotRevoke() {
        RegistryDiff d = RegistryDiff.of(List.of(f("a", A, "nodekey:1")), List.of(f("a", A, "nodekey:2")));
        assertEquals(List.of("nodekey:2"), d.addedKeys());
        assertEquals(List.of("nodekey:1"), d.removedKeys());
        assertEquals(List.of(), d.revoked());
        assertEquals("keys.yml (+1 -1)", d.summary());
    }

    @Test
    void removedPlayerIsRevoked() {
        RegistryDiff d = RegistryDiff.of(List.of(f("a", A, "nodekey:1"), f("b", B, "nodekey:2")), List.of(f("a", A, "nodekey:1")));
        assertEquals(List.of(B), d.revoked());
        assertEquals(List.of("nodekey:2"), d.removedKeys());
        assertEquals(List.of(), d.addedKeys());
    }

    @Test
    void unchangedIsEmpty() {
        RegistryDiff d = RegistryDiff.of(List.of(f("a", A, "nodekey:1")), List.of(f("a", A, "nodekey:1")));
        assertEquals("", d.summary());
        assertEquals(List.of(), d.revoked());
    }
}
