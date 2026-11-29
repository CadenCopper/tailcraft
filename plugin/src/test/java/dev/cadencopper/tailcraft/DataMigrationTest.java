package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class DataMigrationTest {
    @TempDir Path plugins;

    @Test
    void migrate_movesOldFolder() throws IOException {
        Path old = plugins.resolve("TailcatGate");
        Files.createDirectories(old.resolve("state"));
        Files.write(old.resolve("state/server-state.json"), "x".getBytes());
        Files.writeString(old.resolve("keys.yml"), "friends: {}");
        assertEquals(DataMigration.Outcome.MOVED, DataMigration.migrate(plugins));
        assertArrayEquals("x".getBytes(), Files.readAllBytes(plugins.resolve("TailCraft/state/server-state.json")));
        assertTrue(Files.exists(plugins.resolve("TailCraft/keys.yml")));
        assertFalse(Files.exists(old));
    }

    @Test
    void migrate_nothingWhenNoOldFolder() {
        assertEquals(DataMigration.Outcome.NOTHING, DataMigration.migrate(plugins));
    }

    @Test
    void migrate_bothPresentKeepsBoth() throws IOException {
        Files.createDirectories(plugins.resolve("TailcatGate"));
        Files.createDirectories(plugins.resolve("TailCraft"));
        Files.writeString(plugins.resolve("TailcatGate/a"), "old");
        Files.writeString(plugins.resolve("TailCraft/b"), "new");
        assertEquals(DataMigration.Outcome.BOTH_PRESENT_USING_NEW, DataMigration.migrate(plugins));
        assertEquals("old", Files.readString(plugins.resolve("TailcatGate/a")));
        assertEquals("new", Files.readString(plugins.resolve("TailCraft/b")));
        assertFalse(Files.exists(plugins.resolve("TailCraft/a")));
    }

    @Test
    void migrate_newOnly() throws IOException {
        Files.createDirectories(plugins.resolve("TailCraft"));
        assertEquals(DataMigration.Outcome.NOTHING, DataMigration.migrate(plugins));
    }
}
