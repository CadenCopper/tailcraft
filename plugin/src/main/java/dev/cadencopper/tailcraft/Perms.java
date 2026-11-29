package dev.cadencopper.tailcraft;

import java.util.List;
import java.util.Locale;

final class Perms {
    static final String INVITE = "tailcraft.invite", ADD = "tailcraft.add", REMOVE = "tailcraft.remove",
            LIST = "tailcraft.list", STATUS = "tailcraft.status", RELOAD = "tailcraft.reload",
            NOTIFY = "tailcraft.notify", ADMIN = "tailcraft.admin";

    /** Single ordered subcommand list, shared with Completions and the usage line. */
    static final List<String> SUBCOMMANDS = List.of("invite", "add", "remove", "list", "status", "reload");

    private Perms() { }

    /** Permission for a subcommand, or null if the subcommand is unknown. */
    static String forSubcommand(String sub) {
        return switch (sub.toLowerCase(Locale.ROOT)) {
            case "invite" -> INVITE;
            case "add" -> ADD;
            case "remove" -> REMOVE;
            case "list" -> LIST;
            case "status" -> STATUS;
            case "reload" -> RELOAD;
            default -> null;
        };
    }
}
