package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import java.io.InputStreamReader;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.configuration.file.YamlConfiguration;
import org.junit.jupiter.api.Test;

class MessagesTest {
    private static String plain(Component c) {
        return PlainTextComponentSerializer.plainText().serialize(c);
    }

    private static YamlConfiguration yaml(String s) {
        YamlConfiguration y = new YamlConfiguration();
        try {
            y.loadFromString(s);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
        return y;
    }

    private static final YamlConfiguration DEFAULTS = yaml("prefix: '[T] '\nhi: '<green>Hi <name>'\n");

    @Test
    void render_usesOverrideWhenPresent() {
        Messages m = new Messages(DEFAULTS, yaml("hi: 'Yo <name>'"), x -> fail(x));
        assertEquals("[T] Yo bob", plain(m.render("hi", Map.of("name", "bob"))));
    }

    @Test
    void has_knowsOnlyTheJarDefaults() {
        Messages m = new Messages(DEFAULTS, yaml("extra: 'x'"), x -> fail(x));
        assertTrue(m.has("hi"));
        assertFalse(m.has("extra"));
    }

    @Test
    void render_fallsBackToDefaultForMissingKey() {
        Messages m = new Messages(DEFAULTS, yaml(""), x -> fail(x));
        assertEquals("Hi bob", plain(m.raw("hi", Map.of("name", "bob"))));
    }

    @Test
    void render_invalidOverrideFallsBackAndWarnsOnce() {
        List<String> warns = new ArrayList<>();
        Messages m = new Messages(DEFAULTS, yaml("hi: '<red>unclosed <bold'"), warns::add);
        assertEquals("Hi bob", plain(m.raw("hi", Map.of("name", "bob"))));
        assertEquals("Hi bob", plain(m.raw("hi", Map.of("name", "bob"))));
        assertEquals(1, warns.size());
    }

    @Test
    void placeholders_areNotParsed() {
        Messages m = new Messages(DEFAULTS, yaml(""), x -> fail(x));
        assertEquals("Hi <red>x", plain(m.raw("hi", Map.of("name", "<red>x"))));
    }

    @Test
    void validOverrideWithAngleBracketPlaceholderIsKept() {
        List<String> warns = new ArrayList<>();
        Messages m = new Messages(DEFAULTS, yaml("hi: 'Yo <name>'"), warns::add);
        assertEquals("[T] Yo a<b>", plain(m.render("hi", Map.of("name", "a<b>"))));
        assertEquals(List.of(), warns);
    }

    @Test
    void typoedPlaceholderFallsBackAndWarnsOnce() {
        List<String> warns = new ArrayList<>();
        Messages m = new Messages(DEFAULTS, yaml("hi: 'Hi <nam>'"), warns::add);
        assertEquals("Hi bob", plain(m.raw("hi", Map.of("name", "bob"))));
        m.raw("hi", Map.of("name", "bob"));
        assertEquals(1, warns.size());
    }

    @Test
    void unknownTagFallsBackAndWarnsOnce() {
        List<String> warns = new ArrayList<>();
        Messages m = new Messages(DEFAULTS, yaml("hi: '<notatag>hi'"), warns::add);
        assertEquals("Hi bob", plain(m.raw("hi", Map.of("name", "bob"))));
        m.raw("hi", Map.of("name", "bob"));
        assertEquals(1, warns.size());
    }

    @Test
    void prefixPrepended() {
        Messages m = new Messages(DEFAULTS, yaml(""), x -> fail(x));
        assertEquals("[T] Hi a", plain(m.render("hi", Map.of("name", "a"))));
    }

    @Test
    void everyDefaultKeyParses() throws Exception {
        YamlConfiguration jar;
        try (Reader r = new InputStreamReader(getClass().getResourceAsStream("/messages.yml"), StandardCharsets.UTF_8)) {
            jar = YamlConfiguration.loadConfiguration(r);
        }
        Map<String, String> all = Map.ofEntries(Map.entry("name", "n"), Map.entry("key", "k"), Map.entry("error", "e"),
                Map.entry("line", "l"), Map.entry("platform", "p"), Map.entry("connected", "yes"), Map.entry("version", "v"),
                Map.entry("address", "a"), Map.entry("value", "x"), Map.entry("count", "1"), Map.entry("approved", "2"), Map.entry("uptime", "9s"), Map.entry("id", "9"),
                Map.entry("changes", "c"), Map.entry("usage", "/tailcraft add <player> <key>"), Map.entry("description", "d"),
                Map.entry("permission", "tailcraft.add"), Map.entry("sub", "x"), Map.entry("command", "/tailcraft remove n --force"),
                Map.entry("online", "1"), Map.entry("invited", "2"), Map.entry("url", "https://example.com/g"));
        List<String> warns = new ArrayList<>();
        // Defaults as overrides: any parse failure would warn instead of rendering.
        Messages m = new Messages(jar, jar, warns::add);
        for (String k : jar.getKeys(false)) m.raw(k, all);
        assertEquals(List.of(), warns);
    }

    @Test
    void freshFolderGetsHeaderOnlyOverridesAndRewrittenReference(@org.junit.jupiter.api.io.TempDir java.io.File dir) throws Exception {
        Messages.writeFiles(dir, getClass().getResourceAsStream("/messages.yml"));
        YamlConfiguration over = YamlConfiguration.loadConfiguration(new java.io.File(dir, "messages.yml"));
        assertEquals(java.util.Set.of(), over.getKeys(false));
        java.nio.file.Files.writeString(new java.io.File(dir, "messages-default.yml").toPath(), "prefix: edited");
        java.nio.file.Files.writeString(new java.io.File(dir, "messages.yml").toPath(), "prefix: mine");
        Messages.writeFiles(dir, getClass().getResourceAsStream("/messages.yml"));
        assertEquals("mine", YamlConfiguration.loadConfiguration(new java.io.File(dir, "messages.yml")).getString("prefix"));
        YamlConfiguration ref = YamlConfiguration.loadConfiguration(new java.io.File(dir, "messages-default.yml"));
        assertEquals("<gray>[<aqua>TailCraft</aqua>] </gray>", ref.getString("prefix"));
    }
}
