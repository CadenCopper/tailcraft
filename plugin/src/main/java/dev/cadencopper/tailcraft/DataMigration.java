package dev.cadencopper.tailcraft;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;

/** One-time move of the old plugins/TailcatGate data folder to plugins/TailCraft. */
final class DataMigration {
    enum Outcome { NOTHING, MOVED, BOTH_PRESENT_USING_NEW }

    private DataMigration() {}

    static Outcome migrate(Path pluginsDir) {
        Path old = pluginsDir.resolve("TailcatGate"), now = pluginsDir.resolve("TailCraft");
        if (!Files.isDirectory(old)) return Outcome.NOTHING;
        if (Files.exists(now)) return Outcome.BOTH_PRESENT_USING_NEW;
        try {
            Files.move(old, now, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
        return Outcome.MOVED;
    }
}
