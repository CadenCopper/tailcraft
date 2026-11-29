package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class KeyRegistryTest {
    @TempDir Path dir;

    static final String K1 = "nodekey:" + "a".repeat(64);
    static final String K2 = "nodekey:" + "b".repeat(64);

    static Friend f(String name, String key) {
        return new Friend(name, UUID.randomUUID(), key, Instant.parse("2026-11-16T10:15:30Z"), "console");
    }

    @Test
    void saveThenReloadGivesEqualFriend() throws IOException {
        File file = dir.resolve("keys.yml").toFile();
        KeyRegistry r = new KeyRegistry(file);
        Friend a = f("Alice", K1);
        r.put(a);
        r.save();
        assertEquals(a, new KeyRegistry(file).byName("alice").orElseThrow());
    }

    @Test
    void putSameNameOtherCaseReplacesAndReturnsOld() {
        KeyRegistry r = new KeyRegistry(dir.resolve("keys.yml").toFile());
        Friend a = f("Alice", K1);
        assertTrue(r.put(a).isEmpty());
        Friend b = f("ALICE", K2);
        assertEquals(List.of(a), r.put(b));
        assertEquals(1, r.all().size());
        assertEquals("ALICE", r.byName("alice").orElseThrow().name());
        assertTrue(r.byKey(K1).isEmpty());
    }

    @Test
    void namesDifferingOnlyByDotVsUnderscoreBothSurvive() throws IOException {
        File file = dir.resolve("keys.yml").toFile();
        KeyRegistry r = new KeyRegistry(file);
        r.put(f(".Steve", K1));
        r.put(f("_Steve", K2));
        r.save();
        KeyRegistry r2 = new KeyRegistry(file);
        assertEquals(2, r2.all().size());
        assertEquals(K1, r2.byName(".steve").orElseThrow().nodeKey());
        assertEquals(K2, r2.byName("_steve").orElseThrow().nodeKey());
    }

    @Test
    void sameUuidUnderNewNameReplacesOldEntry() throws IOException {
        File file = dir.resolve("keys.yml").toFile();
        KeyRegistry r = new KeyRegistry(file);
        UUID u = UUID.randomUUID();
        Instant t = Instant.parse("2026-11-16T10:15:30Z");
        Friend old = new Friend("OldName", u, K1, t, "console");
        Friend neu = new Friend("NewName", u, K2, t, "console");
        r.put(old);
        assertEquals(List.of(old), r.put(neu));
        assertEquals(List.of(neu), r.all());
        assertTrue(r.byKey(K1).isEmpty());
        r.save();
        assertEquals(List.of(neu), new KeyRegistry(file).all());
    }

    @Test
    void putEvictingTwoDifferentEntriesReturnsBoth() throws IOException {
        File file = dir.resolve("keys.yml").toFile();
        KeyRegistry r = new KeyRegistry(file);
        UUID u = UUID.randomUUID(), v = UUID.randomUUID();
        Instant t = Instant.parse("2026-11-16T10:15:30Z");
        String k3 = "nodekey:" + "c".repeat(64);
        Friend x = new Friend("A", u, K1, t, "console");
        Friend y = new Friend("B", v, k3, t, "console");
        Friend neu = new Friend("B", u, K2, t, "console");
        r.put(x);
        r.put(y);
        List<Friend> out = r.put(neu);
        assertEquals(2, out.size());
        assertTrue(out.containsAll(List.of(x, y)));
        assertEquals(List.of(neu), r.all());
        assertTrue(r.byKey(K1).isEmpty());
        assertTrue(r.byKey(k3).isEmpty());
        r.save();
        assertEquals(List.of(neu), new KeyRegistry(file).all());
    }

    @Test
    void byKeyFindsFriend() {
        KeyRegistry r = new KeyRegistry(dir.resolve("keys.yml").toFile());
        Friend a = f("Alice", K1);
        r.put(a);
        assertEquals(a, r.byKey(K1).orElseThrow());
    }

    @Test
    void removeUnknownIsEmptyAndKnownIsReturned() {
        KeyRegistry r = new KeyRegistry(dir.resolve("keys.yml").toFile());
        assertTrue(r.remove("nobody").isEmpty());
        Friend a = f("Alice", K1);
        r.put(a);
        assertEquals(a, r.remove("ALICE").orElseThrow());
        assertTrue(r.all().isEmpty());
    }

    @Test
    void corruptFileThrows() throws IOException {
        File file = dir.resolve("keys.yml").toFile();
        Files.writeString(file.toPath(), "friends: [unclosed\n  : : {");
        assertThrows(RuntimeException.class, () -> new KeyRegistry(file));
    }

    @Test
    void failedSaveThrowsAndKeepsPreviousFile() throws IOException {
        Path sub = Files.createDirectory(dir.resolve("sub"));
        File file = sub.resolve("keys.yml").toFile();
        KeyRegistry r = new KeyRegistry(file);
        r.put(f("Alice", K1));
        r.save();
        String before = Files.readString(file.toPath());

        assumeTrue(sub.toFile().setWritable(false), "cannot chmod");
        try {
            assumeTrue(!Files.isWritable(sub), "fs/user ignores directory permissions (root?)");
            r.put(f("Bob", K2));
            assertThrows(IOException.class, r::save);
            assertEquals(before, Files.readString(file.toPath()));
        } finally {
            sub.toFile().setWritable(true);
        }
        try (var s = Files.list(sub)) {
            assertEquals(1, s.count(), "temp file left behind");
        }
    }
}
