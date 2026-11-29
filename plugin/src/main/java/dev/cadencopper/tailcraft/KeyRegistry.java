package dev.cadencopper.tailcraft;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.bukkit.configuration.ConfigurationSection;
import org.bukkit.configuration.InvalidConfigurationException;
import org.bukkit.configuration.file.YamlConfiguration;

/** Approved friends, persisted to keys.yml. Not thread-safe; callers synchronize. */
final class KeyRegistry {
    private final File file;
    private final Map<String, Friend> friends = new LinkedHashMap<>(); // lowercased name -> friend

    /** A missing file is an empty registry; a corrupt one throws (never silently un-approve everyone). */
    KeyRegistry(File file) {
        this.file = file;
        if (!file.exists()) return;
        try {
            YamlConfiguration yml = new YamlConfiguration();
            yml.loadFromString(Files.readString(file.toPath(), StandardCharsets.UTF_8));
            ConfigurationSection sec = yml.getConfigurationSection("friends");
            if (sec == null) return;
            for (String k : sec.getKeys(false)) {
                ConfigurationSection s = sec.getConfigurationSection(k);
                if (s == null) throw new IllegalStateException("bad entry '" + k + "'");
                Friend f = new Friend(
                        req(s, "name"),
                        UUID.fromString(req(s, "uuid")),
                        req(s, "node-key"),
                        Instant.parse(req(s, "added")),
                        req(s, "added-by"));
                friends.put(f.name().toLowerCase(Locale.ROOT), f);
            }
        } catch (IOException | InvalidConfigurationException | RuntimeException e) {
            throw new IllegalStateException("cannot load " + file + ": " + e.getMessage(), e);
        }
    }

    private static String req(ConfigurationSection s, String key) {
        String v = s.getString(key);
        if (v == null) throw new IllegalStateException("missing '" + key + "' in " + s.getName());
        return v;
    }

    /** Adds f, evicting any same-uuid entry (any name) and any same-name entry; returns every evicted entry so callers can revoke their keys. */
    List<Friend> put(Friend f) {
        List<Friend> evicted = new ArrayList<>();
        friends.values().removeIf(x -> {
            boolean hit = x.uuid().equals(f.uuid()) || x.name().equalsIgnoreCase(f.name());
            if (hit) evicted.add(x);
            return hit;
        });
        friends.put(f.name().toLowerCase(Locale.ROOT), f);
        return evicted;
    }

    Optional<Friend> remove(String name) {
        return Optional.ofNullable(friends.remove(name.toLowerCase(Locale.ROOT)));
    }

    Optional<Friend> byName(String name) {
        return Optional.ofNullable(friends.get(name.toLowerCase(Locale.ROOT)));
    }

    Optional<Friend> byKey(String nodeKey) {
        return friends.values().stream().filter(f -> f.nodeKey().equals(nodeKey)).findFirst();
    }

    List<Friend> all() {
        return new ArrayList<>(friends.values());
    }

    /** Writes a temp file beside the target, then atomically moves it over; the old file survives any failure. */
    void save() throws IOException {
        YamlConfiguration yml = new YamlConfiguration();
        for (Friend f : friends.values()) {
            String p = "friends." + f.uuid() + "."; // uuid has no '.', unlike names
            yml.set(p + "name", f.name());
            yml.set(p + "uuid", f.uuid().toString());
            yml.set(p + "node-key", f.nodeKey());
            yml.set(p + "added", f.added().toString());
            yml.set(p + "added-by", f.addedBy());
        }
        Path target = file.toPath().toAbsolutePath();
        Path tmp = null;
        try {
            tmp = Files.createTempFile(target.getParent(), "keys-", ".tmp");
            Files.writeString(tmp, yml.saveToString(), StandardCharsets.UTF_8);
            Files.move(tmp, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException | RuntimeException e) {
            if (tmp != null) try { Files.deleteIfExists(tmp); } catch (IOException ignored) { }
            if (e instanceof IOException io) throw io;
            throw new IOException("save failed: " + e.getMessage(), e);
        }
    }
}
