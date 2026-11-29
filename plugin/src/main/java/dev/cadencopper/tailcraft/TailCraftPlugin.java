package dev.cadencopper.tailcraft;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.configuration.file.YamlConfiguration;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.scheduler.BukkitTask;

public final class TailCraftPlugin extends JavaPlugin implements Listener {
    // All main-thread only.
    File keysFile;
    KeyRegistry registry;
    HelperProcess helper;
    Messages messages;
    String dnsName, scriptUrl, scriptUrlUnix, target;
    String helperName; // null: no helper is bundled for this platform
    private boolean helperStarted;
    private UpdateChecker updateChecker;
    private BukkitTask updateTask;
    private boolean updateLogged;
    private final Set<UUID> notified = ConcurrentHashMap.newKeySet(); // told once per server run

    record ReloadResult(boolean ok, List<String> changes, String error) { }

    final Map<String, Integer> openConnections = new HashMap<>(); // node key -> open tunnel count
    long rejectedCount; // rejected events since the helper last said ready (helper rate-limits them)

    @Override
    public void onEnable() {
        messages = Messages.defaultsOnly(this); // no file access yet: the data folder may still need migrating
        TailCraftCommand command = new TailCraftCommand(this); // registered first so it answers even on early returns
        getCommand("tailcraft").setExecutor(command);
        getCommand("tailcraft").setTabCompleter(command);
        // Checked first: with TailcatGate loaded, moving its folder would pull the data out from under it.
        if (getServer().getPluginManager().getPlugin("TailcatGate") != null) {
            getLogger().severe("TailcatGate is also installed. Remove TailcatGate*.jar from plugins/ and restart; not starting the helper.");
            return;
        }
        // The Bukkit data folder is plugins/TailCraft; move the old one in before anything reads it.
        try {
            switch (DataMigration.migrate(getDataFolder().getParentFile().toPath())) {
                case MOVED -> getLogger().info("Moved plugins/TailcatGate to plugins/TailCraft (server identity kept)");
                case BOTH_PRESENT_USING_NEW -> getLogger().warning("plugins/TailcatGate is ignored; plugins/TailCraft is in use");
                case NOTHING -> { }
            }
        } catch (RuntimeException e) {
            getLogger().severe("Cannot move plugins/TailcatGate to plugins/TailCraft (" + e.getMessage()
                    + "). TailCraft is disabled and the helper was not started.");
            getServer().getPluginManager().disablePlugin(this);
            return;
        }
        YamlConfiguration cfg;
        try {
            cfg = ConfigMigrator.loadMigrated(this);
        } catch (IOException | org.bukkit.configuration.InvalidConfigurationException | RuntimeException e) {
            getLogger().severe("Cannot read config.yml (" + e.getMessage()
                    + "). Fix or move it aside; TailCraft is disabled and the helper was not started.");
            getServer().getPluginManager().disablePlugin(this);
            return;
        }
        messages = Messages.load(this);
        keysFile = new File(getDataFolder(), "keys.yml");
        try {
            registry = new KeyRegistry(keysFile);
        } catch (IllegalStateException e) {
            getLogger().severe("Cannot read " + keysFile.getAbsolutePath() + " (" + e.getMessage()
                    + "). Fix or move it aside; TailCraft is disabled and the helper was not started.");
            getServer().getPluginManager().disablePlugin(this);
            return;
        }
        updateChecker = new UpdateChecker(getPluginMeta().getVersion(), UpdateChecker.LATEST, java.net.http.HttpClient.newHttpClient(), getLogger());
        getServer().getPluginManager().registerEvents(this, this);
        scheduleUpdateCheck(cfg.getBoolean("update-check", true));
        dnsName = cfg.getString("dns-name", "");
        scriptUrl = InviteBuilder.scriptUrl(cfg.getString("join-script-url-windows", ""), getPluginMeta().getVersion(), "join.ps1");
        scriptUrlUnix = InviteBuilder.scriptUrl(cfg.getString("join-script-url-unix", ""), getPluginMeta().getVersion(), "join.sh");
        target = cfg.getString("target", "127.0.0.1");
        helperName = Platform.helperFor(System.getProperty("os.name"), System.getProperty("os.arch")).orElse(null);
        helper = newHelper(target);

        if (!scriptUrl.isEmpty() && !InviteBuilder.isSafeScriptUrl(scriptUrl)) {
            getLogger().warning("join-script-url-windows is not a safe https URL; /tailcraft invite will refuse to print it");
        }
        if (!scriptUrlUnix.isEmpty() && !InviteBuilder.isSafeScriptUrl(scriptUrlUnix)) {
            getLogger().warning("join-script-url-unix is not a safe https URL; /tailcraft invite will leave it out");
        }
        if (!dnsName.isEmpty() && !InviteBuilder.isSafeAddress(dnsName)) {
            getLogger().severe("dns-name '" + dnsName + "' has characters outside [A-Za-z0-9._:-]; not starting the helper");
            return;
        }
        startHelper();
    }

    private void startHelper() {
        helperStarted = true;
        if (helperName == null) {
            getLogger().severe(PlainTextComponentSerializer.plainText().serialize(messages.raw("helper-unsupported-platform",
                    Map.of("platform", System.getProperty("os.name") + "/" + System.getProperty("os.arch")))));
            return;
        }
        try { // a leftover from the TailcatGate-era jar
            Files.deleteIfExists(getDataFolder().toPath().resolve("bin/tailcat-gate-helper-linux-amd64"));
        } catch (IOException e) {
            getLogger().warning("Cannot delete the old bin/tailcat-gate-helper-linux-amd64: " + e.getMessage());
        }
        helper.start();
    }

    void revokePlayer(java.util.UUID uuid) {
        org.bukkit.Bukkit.getOfflinePlayer(uuid).setWhitelisted(false);
        org.bukkit.entity.Player online = org.bukkit.Bukkit.getPlayer(uuid);
        if (online != null) online.kick(messages.raw("revoked", Map.of()));
    }

    /**
     * The helper stops accepting the key at once; its open tunnels close a second later, so a kick sent just
     * before reaches the player instead of leaving them to time out. Skipped if the key was re-added meanwhile.
     */
    void cutOff(String nodeKey) {
        helper.send(HelperProtocol.remove(nodeKey));
        getServer().getScheduler().runTaskLater(this, () -> {
            if (registry.byKey(nodeKey).isEmpty()) helper.send(HelperProtocol.disconnect(nodeKey));
        }, 20L);
    }

    private HelperProcess newHelper(String host) {
        Path data = getDataFolder().toPath();
        return new HelperProcess(this, data.resolve("bin"), helperName, data.resolve("state"), host + ":" + getServer().getPort(), this::onEvent,
                () -> registry.all().stream().map(Friend::nodeKey).toList());
    }

    /**
     * Re-reads config.yml, messages.yml and keys.yml; nothing is swapped in unless all of them load and validate.
     * The migrated config.yml is saved even if the rest of the reload fails, on purpose (migration is idempotent, config.yml.bak is kept).
     */
    ReloadResult reload() {
        YamlConfiguration cfg;
        Messages msgs;
        KeyRegistry reg;
        try {
            cfg = ConfigMigrator.loadMigrated(this);
            msgs = Messages.loadStrict(this);
            reg = new KeyRegistry(keysFile);
            if (reg.all().isEmpty() && !registry.all().isEmpty() && !Files.readString(keysFile.toPath()).isBlank()) {
                return new ReloadResult(false, List.of(), "keys.yml is not empty but lists no friends (a typo in 'friends:'?); not revoking everyone");
            }
        } catch (IOException | org.bukkit.configuration.InvalidConfigurationException | RuntimeException e) {
            return new ReloadResult(false, List.of(), e.getMessage() != null ? e.getMessage() : e.toString());
        }
        String dns = cfg.getString("dns-name", "");
        if (!dns.isEmpty() && !InviteBuilder.isSafeAddress(dns)) {
            return new ReloadResult(false, List.of(), "dns-name '" + dns + "' has characters outside [A-Za-z0-9._:-]");
        }
        String url = InviteBuilder.scriptUrl(cfg.getString("join-script-url-windows", ""), getPluginMeta().getVersion(), "join.ps1");
        String urlUnix = InviteBuilder.scriptUrl(cfg.getString("join-script-url-unix", ""), getPluginMeta().getVersion(), "join.sh");
        if (!urlUnix.isEmpty() && !InviteBuilder.isSafeScriptUrl(urlUnix)) {
            getLogger().warning("join-script-url-unix is not a safe https URL; /tailcraft invite will leave it out");
        }
        String newTarget = cfg.getString("target", "127.0.0.1");
        if (!url.isEmpty() && !InviteBuilder.isSafeScriptUrl(url)) {
            getLogger().warning("join-script-url-windows is not a safe https URL; /tailcraft invite will refuse to print it");
        }

        List<String> changes = new ArrayList<>();
        if (!dns.equals(dnsName)) changes.add("dns-name");
        if (!url.equals(scriptUrl)) changes.add("join-script-url-windows");
        if (!urlUnix.equals(scriptUrlUnix)) changes.add("join-script-url-unix");
        RegistryDiff diff = RegistryDiff.of(registry.all(), reg.all());
        boolean targetChanged = !newTarget.equals(target);
        if (targetChanged) changes.add("target");
        if (!diff.summary().isEmpty()) changes.add(diff.summary());

        messages = msgs;
        scheduleUpdateCheck(cfg.getBoolean("update-check", true));
        dnsName = dns;
        scriptUrl = url;
        scriptUrlUnix = urlUnix;
        registry = reg;
        if (targetChanged || !helperStarted) {
            helper.stop(); // a new helper reads the key list itself at spawn
            target = newTarget;
            helper = newHelper(newTarget);
            startHelper();
        } else {
            diff.revoked().forEach(this::revokePlayer); // kick first, while their tunnel still carries the message
            diff.addedKeys().forEach(k -> helper.send(HelperProtocol.add(k)));
            diff.removedKeys().forEach(this::cutOff);
            return new ReloadResult(true, changes, null);
        }
        diff.revoked().forEach(this::revokePlayer);
        return new ReloadResult(true, changes, null);
    }

    @Override
    public void onDisable() {
        if (updateTask != null) updateTask.cancel();
        if (helper != null) helper.stop();
    }

    void reloadRegistry() {
        try {
            registry = new KeyRegistry(keysFile);
        } catch (IllegalStateException e) {
            getLogger().severe("Cannot reload " + keysFile.getAbsolutePath() + ": " + e.getMessage());
        }
    }

    private void scheduleUpdateCheck(boolean enabled) {
        if (updateTask != null) updateTask.cancel();
        updateTask = null;
        if (!enabled) return;
        updateTask = getServer().getScheduler().runTaskTimerAsynchronously(this, () -> updateChecker.check().thenRun(() -> {
            if (isEnabled()) getServer().getScheduler().runTask(this, this::announceUpdate);
        }), 0L, 24L * 60 * 60 * 20);
    }

    /** Main thread. One plain INFO line the first time a newer version is seen. */
    private void announceUpdate() {
        if (updateLogged) return;
        updateChecker.latestNewer().ifPresent(v -> {
            updateLogged = true;
            getLogger().info(PlainTextComponentSerializer.plainText().serialize(messages.raw("update-available", Map.of("version", v))));
        });
    }

    @EventHandler
    public void onJoin(PlayerJoinEvent e) {
        if (!e.getPlayer().hasPermission(Perms.NOTIFY)) return;
        updateChecker.latestNewer().ifPresent(v -> {
            if (notified.add(e.getPlayer().getUniqueId())) e.getPlayer().sendMessage(messages.render("update-available", Map.of("version", v)));
        });
    }

    java.util.Optional<String> latestNewer() {
        return updateChecker == null ? java.util.Optional.empty() : updateChecker.latestNewer();
    }

    private void onEvent(HelperProtocol.Event e) {
        String key = e.fields().getOrDefault("key", "");
        switch (e.type()) {
            case "ready" -> {
                openConnections.clear(); // a fresh helper has no tunnels
                rejectedCount = 0;
                getLogger().info("Helper ready at address " + e.fields().get("address")
                        + " (full " + e.fields().get("fullAddress") + ")");
            }
            case "client-connected" -> openConnections.merge(key, 1, Integer::sum);
            case "client-disconnected" -> openConnections.computeIfPresent(key, (k, n) -> n > 1 ? n - 1 : null);
            case "rejected" -> { // FINE: friend watchdogs probe every 30 s, so INFO would spam forever
                rejectedCount++;
                getLogger().fine("Rejected unapproved key " + key);
            }
            case "log" -> getLogger().info("helper: " + e.fields().get("msg"));
            case "error" -> getLogger().warning("helper error: " + e.fields().get("msg"));
            default -> getLogger().fine("helper event " + e);
        }
    }
}
