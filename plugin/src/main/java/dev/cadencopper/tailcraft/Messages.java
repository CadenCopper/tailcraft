package dev.cadencopper.tailcraft;

import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.minimessage.MiniMessage;
import net.kyori.adventure.text.minimessage.tag.resolver.Placeholder;
import net.kyori.adventure.text.minimessage.tag.resolver.TagResolver;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.configuration.file.YamlConfiguration;
import org.bukkit.plugin.Plugin;

/** MiniMessage texts from the jar's messages.yml, overridable per key in plugins/TailCraft/messages.yml. */
final class Messages {
    private static final MiniMessage MM = MiniMessage.miniMessage();

    private final YamlConfiguration defaults, overrides;
    private final Consumer<String> warn;
    private final Set<String> warned = new HashSet<>();

    Messages(YamlConfiguration defaults, YamlConfiguration overrides, Consumer<String> warn) {
        this.defaults = defaults;
        this.overrides = overrides;
        this.warn = warn;
    }

    /** True when the jar defines this key (overrides can't add keys). */
    boolean has(String key) {
        return defaults.contains(key);
    }

    Component render(String key, Map<String, String> placeholders) {
        return raw("prefix", Map.of()).append(raw(key, placeholders));
    }

    Component raw(String key, Map<String, String> placeholders) {
        TagResolver.Builder tags = TagResolver.builder();
        placeholders.forEach((k, v) -> tags.resolver(Placeholder.unparsed(k, v)));
        TagResolver resolver = tags.build();
        String custom = overrides.getString(key);
        if (custom != null) {
            try {
                Component c = MM.deserialize(custom, resolver);
                // Lenient MiniMessage keeps a broken or unknown tag as literal text; a '<' left over means a typo.
                if (PlainTextComponentSerializer.plainText().serialize(MM.deserialize(custom, blank(placeholders))).contains("<")) {
                    throw new IllegalArgumentException("unknown or unclosed tag");
                }
                return c;
            } catch (RuntimeException e) {
                if (warned.add(key)) warn.accept("messages.yml: '" + key + "' is invalid (" + e.getMessage() + "); using the default");
            }
        }
        return MM.deserialize(defaults.getString(key, key), resolver);
    }

    private static TagResolver blank(Map<String, String> placeholders) {
        TagResolver.Builder b = TagResolver.builder();
        placeholders.keySet().forEach(k -> b.resolver(Placeholder.unparsed(k, "")));
        return b.build();
    }

    /** Only the jar's defaults; usable before the data folder is safe to touch. */
    static Messages defaultsOnly(Plugin p) {
        return new Messages(jarDefaults(p), new YamlConfiguration(), p.getLogger()::warning);
    }

    /** For onEnable: an unreadable messages.yml only warns and the defaults are used. */
    static Messages load(Plugin p) {
        try {
            return loadStrict(p);
        } catch (IOException | org.bukkit.configuration.InvalidConfigurationException e) {
            p.getLogger().warning("Cannot read messages.yml (" + e.getMessage() + "); using the defaults");
            return defaultsOnly(p);
        }
    }

    /** For reload: an unreadable messages.yml throws so the caller can keep the old messages. */
    static Messages loadStrict(Plugin p) throws IOException, org.bukkit.configuration.InvalidConfigurationException {
        File f = new File(p.getDataFolder(), "messages.yml");
        writeFiles(p.getDataFolder(), p.getResource("messages.yml"));
        YamlConfiguration over = new YamlConfiguration();
        over.load(f);
        return new Messages(jarDefaults(p), over, p.getLogger()::warning);
    }

    private static final String OVERRIDES_HEADER = """
            # Your TailCraft message overrides. Only keys listed here replace the built-in text; an empty file means all defaults.
            # To change a message, copy its line from messages-default.yml (same folder) into this file and edit it.
            # Use MiniMessage tags only: a literal "<" makes a text invalid and the default is used (a warning is logged).
            # <name>-style tags are filled in by the plugin; keep them as they are. Delete a line to get the default back.
            """;
    private static final String DEFAULT_HEADER = """
            # REFERENCE ONLY: rewritten from the plugin jar at every start/reload, so edits here are ignored.
            # Copy the lines you want to change into messages.yml.
            """;

    /** Creates a header-only messages.yml if missing and always rewrites messages-default.yml from the jar. */
    static void writeFiles(File dir, java.io.InputStream jar) throws IOException {
        if (jar == null) throw new IOException("messages.yml missing from the jar");
        String body = new String(jar.readAllBytes(), StandardCharsets.UTF_8).lines()
                .dropWhile(l -> l.startsWith("#")).collect(java.util.stream.Collectors.joining("\n", "", "\n"));
        java.nio.file.Files.createDirectories(dir.toPath());
        File over = new File(dir, "messages.yml");
        if (!over.exists()) java.nio.file.Files.writeString(over.toPath(), OVERRIDES_HEADER);
        java.nio.file.Files.writeString(new File(dir, "messages-default.yml").toPath(), DEFAULT_HEADER + body);
    }

    private static YamlConfiguration jarDefaults(Plugin p) {
        java.io.InputStream in = p.getResource("messages.yml");
        if (in == null) throw new IllegalStateException("messages.yml missing from the jar");
        try (Reader r = new InputStreamReader(in, StandardCharsets.UTF_8)) {
            return YamlConfiguration.loadConfiguration(r);
        } catch (IOException e) {
            throw new IllegalStateException("messages.yml missing from the jar", e);
        }
    }
}
