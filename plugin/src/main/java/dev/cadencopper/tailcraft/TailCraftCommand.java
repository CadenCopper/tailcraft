package dev.cadencopper.tailcraft;

import com.destroystokyo.paper.profile.PlayerProfile;
import java.io.IOException;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.event.HoverEvent;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.Bukkit;
import org.bukkit.OfflinePlayer;
import org.bukkit.command.Command;
import org.bukkit.command.TabExecutor;
import org.bukkit.command.CommandSender;
import org.bukkit.entity.Player;
import org.jetbrains.annotations.NotNull;

/** /tailcraft help|invite|add|remove|list|status|reload. Each subcommand checks its own tailcraft.* permission; every outcome gets a reply. */
final class TailCraftCommand implements TabExecutor {
    private final TailCraftPlugin p;

    TailCraftCommand(TailCraftPlugin p) {
        this.p = p;
    }

    private static final Map<String, String> NONE = Map.of();

    private Messages m() {
        return p.messages;
    }

    @Override
    public boolean onCommand(@NotNull CommandSender s, @NotNull Command cmd, @NotNull String label, @NotNull String[] a) {
        String sub = a.length == 0 ? "help" : a[0].toLowerCase(Locale.ROOT);
        List<String> visible = Usage.visible(s::hasPermission);
        if (visible.isEmpty()) { // says nothing about which commands exist
            s.sendMessage(m().render("no-permission-any", NONE));
            return true;
        }
        if (sub.equals("help")) {
            help(s, visible);
            return true;
        }
        String perm = Perms.forSubcommand(sub);
        if (perm == null) {
            s.sendMessage(m().render("unknown-subcommand", Map.of("sub", a[0])).clickEvent(ClickEvent.runCommand("/tailcraft help")));
            return true;
        }
        if (!s.hasPermission(perm)) {
            s.sendMessage(m().render("no-permission", NONE));
            return true;
        }
        if (!Usage.argsOk(a)) {
            s.sendMessage(m().render("usage-error", Map.of("usage", Usage.syntax(sub))));
            if (m().has("hint-" + sub)) s.sendMessage(m().raw("hint-" + sub, NONE));
            return true;
        }
        if (p.registry == null || p.helper == null) {
            s.sendMessage(m().render("not-running", NONE));
            return true;
        }
        switch (sub) {
            case "invite" -> invite(s);
            case "add" -> add(s, a[1], a[2]);
            case "remove" -> remove(s, a[1], Usage.isForce(a));
            case "list" -> list(s);
            case "status" -> status(s);
            case "reload" -> reload(s);
            default -> throw new IllegalStateException("unhandled subcommand " + sub);
        }
        return true;
    }

    private void help(CommandSender s, List<String> visible) {
        s.sendMessage(m().render("help-header", NONE));
        for (String c : visible) {
            String syntax = Usage.syntax(c);
            String desc = PlainTextComponentSerializer.plainText().serialize(m().raw("desc-" + c, NONE));
            String perm = c.equals("help") ? "none needed" : Perms.forSubcommand(c);
            int cut = syntax.replace(" [", " <").indexOf(" <");
            String fill = cut < 0 ? syntax : syntax.substring(0, cut + 1); // the command up to its first argument
            s.sendMessage(m().raw("help-line", Map.of("usage", syntax, "description", desc))
                    .clickEvent(ClickEvent.suggestCommand(fill))
                    .hoverEvent(HoverEvent.showText(m().raw("help-hover", Map.of("description", desc, "permission", perm)))));
        }
    }

    @Override
    public List<String> onTabComplete(@NotNull CommandSender s, @NotNull Command cmd, @NotNull String label, @NotNull String[] a) {
        List<String> friends = p.registry == null ? List.of() : p.registry.all().stream().map(Friend::name).toList();
        List<String> online = Bukkit.getOnlinePlayers().stream().map(Player::getName).toList();
        return Completions.complete(a, s::hasPermission, friends, online);
    }

    private void reload(CommandSender s) {
        TailCraftPlugin.ReloadResult r = p.reload();
        s.sendMessage(r.ok()
                ? m().render("reload-ok", Map.of("changes", r.changes().isEmpty() ? "no changes" : String.join(", ", r.changes())))
                : m().render("reload-failed", Map.of("error", r.error())));
    }

    private void invite(CommandSender s) {
        boolean win = InviteBuilder.isSafeScriptUrl(p.scriptUrl);
        boolean unix = InviteBuilder.isSafeScriptUrl(p.scriptUrlUnix);
        if (!win && !unix) {
            s.sendMessage(m().render("invite-unavailable", NONE));
            return;
        }
        Optional<String> addr = p.helper.address(); // short form: fullAddress embeds relays and goes stale
        if (p.dnsName.isEmpty() && addr.isEmpty()) {
            s.sendMessage(m().render("invite-no-address", NONE));
            return;
        }
        String host = p.dnsName.isEmpty() ? addr.get() : p.dnsName;
        String winLine = null, unixLine = null;
        try {
            if (win) winLine = InviteBuilder.oneLiner(p.scriptUrl, host);
            if (unix) unixLine = InviteBuilder.unixOneLiner(p.scriptUrlUnix, host);
        } catch (IllegalArgumentException e) {
            s.sendMessage(m().render("invite-unsafe", Map.of("error", String.valueOf(e.getMessage()))));
            return;
        }
        s.sendMessage(m().render("invite-header", NONE));
        if (winLine != null) s.sendMessage(copyable("invite-windows", winLine));
        if (unixLine != null) s.sendMessage(copyable("invite-unix", unixLine));
        String guide = InviteBuilder.guideUrl(p.getPluginMeta().getVersion());
        s.sendMessage(m().raw("invite-guide", Map.of("url", guide)).clickEvent(ClickEvent.openUrl(guide)));
        s.sendMessage(m().raw("invite-next", Map.of("usage", Usage.syntax("add"))));
        if (!p.dnsName.isEmpty()) {
            if (addr.isEmpty()) {
                s.sendMessage(m().render("invite-dns-no-address", NONE));
            } else {
                s.sendMessage(m().render("invite-dns-header", NONE));
                s.sendMessage(copyable("invite-dns-record", InviteBuilder.txtRecord(p.dnsName, addr.get())));
            }
        }
    }

    private Component copyable(String key, String text) {
        return m().raw(key, Map.of("line", text))
                .clickEvent(ClickEvent.copyToClipboard(text))
                .hoverEvent(HoverEvent.showText(m().raw("invite-copy-hover", NONE)));
    }

    private void add(CommandSender s, String name, String rawKey) {
        Optional<String> nk = NodeKeys.normalize(rawKey);
        if (nk.isEmpty()) {
            s.sendMessage(m().render("not-a-node-key", NONE));
            return;
        }
        String key = nk.get();
        s.sendMessage(m().render("looking-up", Map.of("name", name)));
        CompletableFuture.supplyAsync(() -> {
                    PlayerProfile prof = Bukkit.createProfile(name);
                    return prof.complete() && prof.getId() != null ? prof : null;
                })
                .orTimeout(10, TimeUnit.SECONDS)
                .whenComplete((prof, err) -> {
                    try {
                        Bukkit.getScheduler().runTask(p, () -> {
                            if (prof == null) {
                                boolean timedOut = err instanceof TimeoutException || err != null && err.getCause() instanceof TimeoutException;
                                s.sendMessage(m().render(timedOut ? "no-such-account-timeout" : "no-such-account", Map.of("name", name)));
                                return;
                            }
                            addResolved(s, prof.getName(), prof.getId(), key);
                        });
                    } catch (RuntimeException ignored) { } // plugin disabled meanwhile
                });
    }

    private void addResolved(CommandSender s, String name, UUID uuid, String key) {
        Optional<Friend> owner = p.registry.byKey(key);
        if (owner.isPresent() && !owner.get().uuid().equals(uuid) && !owner.get().name().equalsIgnoreCase(name)) {
            // Two friends on one key would let one /tailcraft remove cut off the other.
            s.sendMessage(m().render("key-owned-by", Map.of("name", owner.get().name())));
            return;
        }
        Friend f = new Friend(name, uuid, key, Instant.now(), s.getName());
        List<Friend> evicted = p.registry.put(f);
        try {
            p.registry.save();
        } catch (IOException e) {
            p.getLogger().severe("Cannot save keys.yml: " + e.getMessage());
            s.sendMessage(m().render("save-failed", Map.of("error", String.valueOf(e.getMessage()))));
            p.reloadRegistry(); // drop the unsaved in-memory put
            return;
        }
        p.helper.send(HelperProtocol.add(key));
        // getOfflinePlayer(uuid) has an empty name, which whitelist.json would keep; complete() cached the full profile.
        OfflinePlayer cached = Bukkit.getOfflinePlayerIfCached(name);
        (cached != null && uuid.equals(cached.getUniqueId()) ? cached : Bukkit.getOfflinePlayer(uuid)).setWhitelisted(true);
        for (Friend old : evicted) {
            if (!old.uuid().equals(uuid)) p.revokePlayer(old.uuid()); // evicted entries are players we added
            if (!old.nodeKey().equals(key)) p.cutOff(old.nodeKey());
        }
        s.sendMessage(m().render("added", Map.of("name", name)));
    }

    private void remove(CommandSender s, String name, boolean force) {
        Optional<Friend> f = p.registry.byName(name);
        if (f.isEmpty()) {
            s.sendMessage(m().render("no-such-friend", Map.of("name", name)));
            return;
        }
        if (!force && s instanceof Player self && self.getUniqueId().equals(f.get().uuid())) {
            String again = "/tailcraft remove " + f.get().name() + " " + Usage.FORCE;
            s.sendMessage(m().render("remove-self", Map.of("name", f.get().name(), "command", again))
                    .clickEvent(ClickEvent.suggestCommand(again)));
            return;
        }
        p.revokePlayer(f.get().uuid()); // kick first, while their tunnel still carries the message
        p.registry.remove(name);
        p.cutOff(f.get().nodeKey());
        try {
            p.registry.save();
        } catch (IOException e) {
            p.getLogger().severe("Cannot save keys.yml: " + e.getMessage());
            s.sendMessage(m().render("remove-not-saved", Map.of("name", f.get().name(), "key", f.get().nodeKey(), "error", String.valueOf(e.getMessage()))));
            return;
        }
        s.sendMessage(m().render("removed", Map.of("name", f.get().name())));
    }

    private void list(CommandSender s) {
        List<Friend> all = p.registry.all();
        if (all.isEmpty()) {
            s.sendMessage(m().render("list-empty", NONE));
            return;
        }
        FriendList.Split split = FriendList.split(all, id -> Bukkit.getPlayer(id) != null);
        s.sendMessage(m().render("list-header", Map.of("online", String.valueOf(split.online().size()), "invited", String.valueOf(split.invited().size()))));
        split.online().forEach(n -> s.sendMessage(m().raw("list-online", Map.of("name", n))));
        split.invited().forEach(n -> s.sendMessage(m().raw("list-invited", Map.of("name", n))));
    }

    private void status(CommandSender s) {
        s.sendMessage(m().raw("status-version", Map.of("version", p.getPluginMeta().getVersion())));
        p.latestNewer().ifPresent(v -> s.sendMessage(m().raw("status-update", Map.of("version", v))));
        Optional<Long> up = p.helperName == null ? Optional.empty() : p.helper.uptimeNanos();
        if (p.helperName == null) s.sendMessage(m().raw("status-helper-unsupported", NONE));
        else if (up.isPresent()) s.sendMessage(m().raw("status-helper-up", Map.of("uptime", Status.uptime(up.get()))));
        else s.sendMessage(m().raw(p.helper.running() ? "status-helper-starting" : "status-helper-down", NONE));
        p.helper.region().filter(r -> up.isPresent()).ifPresent(r ->
                s.sendMessage(m().raw(r[0].equals(r[1]) ? "status-region-id" : "status-region", Map.of("name", r[0], "id", r[1]))));
        s.sendMessage(m().raw("status-address", Map.of("address", p.helper.address().orElse("(none)"))));
        s.sendMessage(m().raw("status-full-address", Map.of("address", p.helper.fullAddress().orElse("(none)"))));
        s.sendMessage(m().raw("status-dns-name", Map.of("value", p.dnsName.isEmpty() ? "(not set)" : p.dnsName)));
        long connected = p.registry.all().stream().filter(f -> p.openConnections.getOrDefault(f.nodeKey(), 0) > 0).count();
        s.sendMessage(m().raw("status-friends", Map.of("connected", String.valueOf(connected), "approved", String.valueOf(p.registry.all().size()))));
        s.sendMessage(m().raw("status-rejected", Map.of("count", String.valueOf(p.rejectedCount))));
    }
}
