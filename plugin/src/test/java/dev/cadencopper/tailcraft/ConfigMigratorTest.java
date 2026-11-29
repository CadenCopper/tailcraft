package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import org.bukkit.configuration.InvalidConfigurationException;
import org.bukkit.configuration.file.YamlConfiguration;
import org.junit.jupiter.api.Test;

class ConfigMigratorTest {
    private static YamlConfiguration yaml(String text) throws InvalidConfigurationException {
        YamlConfiguration y = new YamlConfiguration();
        y.options().parseComments(true);
        y.loadFromString(text);
        return y;
    }

    private static YamlConfiguration defaults() throws InvalidConfigurationException {
        return yaml("""
                config-version: 1
                dns-name: ""
                # where the helper forwards to
                target: "127.0.0.1"
                join-script-url-windows: "https://w"
                join-script-url-unix: ""
                update-check: true
                """);
    }

    @Test
    void migrate_addsMissingKeysKeepsValues() throws Exception {
        YamlConfiguration user = yaml("target: \"192.0.2.10\"\n");
        assertTrue(ConfigMigrator.migrate(user, defaults()));
        assertEquals("192.0.2.10", user.getString("target"));
        assertTrue(user.getBoolean("update-check"));
        assertEquals(1, user.getInt("config-version"));
    }

    @Test
    void migrate_dropsLegacyScriptUrlAndUsesDefault() throws Exception {
        YamlConfiguration user = yaml("join-script-url: \"https://a\"\n");
        java.util.List<String> info = new java.util.ArrayList<>();
        assertTrue(ConfigMigrator.migrate(user, defaults(), info::add));
        assertEquals("https://w", user.getString("join-script-url-windows"));
        assertFalse(user.contains("join-script-url"));
        assertEquals(1, info.size());
    }

    @Test
    void migrate_keepsUnknownKeys() throws Exception {
        YamlConfiguration user = yaml("foo: 1\n");
        ConfigMigrator.migrate(user, defaults());
        assertEquals(1, user.getInt("foo"));
    }

    @Test
    void migrate_noopWhenCurrent() throws Exception {
        assertFalse(ConfigMigrator.migrate(defaults(), defaults()));
    }

    @Test
    void migrate_keepsComments() throws Exception {
        YamlConfiguration user = yaml("# mine\ntarget: \"192.0.2.10\"\n");
        ConfigMigrator.migrate(user, defaults());
        assertTrue(user.saveToString().contains("# mine"));
    }

    @Test
    void migrate_existingWindowsUrlWins() throws Exception {
        YamlConfiguration user = yaml("join-script-url: \"https://old\"\njoin-script-url-windows: \"https://new\"\n");
        ConfigMigrator.migrate(user, defaults());
        assertEquals("https://new", user.getString("join-script-url-windows"));
        assertFalse(user.contains("join-script-url"));
    }

    @Test
    void migrate_legacyRuleSkippedWhenVersioned() throws Exception {
        YamlConfiguration user = yaml("config-version: 1\njoin-script-url: \"https://old\"\n");
        ConfigMigrator.migrate(user, defaults());
        assertEquals("https://w", user.getString("join-script-url-windows"));
        assertEquals("https://old", user.getString("join-script-url"));
    }
}
