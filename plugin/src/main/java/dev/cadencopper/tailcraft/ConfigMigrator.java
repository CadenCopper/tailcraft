package dev.cadencopper.tailcraft;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.function.Consumer;
import org.bukkit.configuration.InvalidConfigurationException;
import org.bukkit.configuration.file.YamlConfiguration;
import org.bukkit.plugin.Plugin;

/** Brings a user's config.yml up to the jar's version without losing their values or comments. */
final class ConfigMigrator {
    private ConfigMigrator() { }

    /** Mutates user; true if anything changed. Unknown keys are left alone. */
    static boolean migrate(YamlConfiguration user, YamlConfiguration defaults) {
        return migrate(user, defaults, s -> { });
    }

    /** As above; info receives one line per notable change worth logging. */
    static boolean migrate(YamlConfiguration user, YamlConfiguration defaults, Consumer<String> info) {
        boolean changed = false;
        // Every pre-rename URL points at a script defining only Join-Tailcat, so it is dropped, not carried over.
        if (!user.contains("config-version") && user.contains("join-script-url")) {
            user.set("join-script-url", null);
            info.accept("Replaced the pre-TailCraft join-script-url with the TailCraft installer URL");
            changed = true;
        }
        for (String key : defaults.getKeys(true)) {
            if (defaults.isConfigurationSection(key) || user.contains(key)) continue;
            user.set(key, defaults.get(key));
            user.setComments(key, defaults.getComments(key));
            user.setInlineComments(key, defaults.getInlineComments(key));
            changed = true;
        }
        if (user.getInt("config-version", -1) != defaults.getInt("config-version")) {
            user.set("config-version", defaults.getInt("config-version"));
            changed = true;
        }
        return changed;
    }

    /** Reads config.yml from the data folder (writing the jar's copy first if absent), migrates and saves it, keeping config.yml.bak once. */
    static YamlConfiguration loadMigrated(Plugin p) throws IOException, InvalidConfigurationException {
        File f = new File(p.getDataFolder(), "config.yml");
        if (!f.exists()) p.saveResource("config.yml", false);
        YamlConfiguration user = new YamlConfiguration();
        user.options().parseComments(true);
        user.loadFromString(Files.readString(f.toPath(), StandardCharsets.UTF_8));
        YamlConfiguration defaults = new YamlConfiguration();
        defaults.options().parseComments(true);
        try (InputStream in = p.getResource("config.yml")) {
            if (in == null) throw new IOException("config.yml missing from the jar");
            defaults.load(new InputStreamReader(in, StandardCharsets.UTF_8));
        }
        if (migrate(user, defaults, p.getLogger()::info)) {
            File bak = new File(p.getDataFolder(), "config.yml.bak");
            if (!bak.exists()) Files.copy(f.toPath(), bak.toPath(), StandardCopyOption.COPY_ATTRIBUTES);
            user.save(f);
            p.getLogger().info("Migrated config.yml to version " + defaults.getInt("config-version"));
        }
        return user;
    }
}
