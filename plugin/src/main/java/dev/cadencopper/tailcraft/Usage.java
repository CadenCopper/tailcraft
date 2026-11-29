package dev.cadencopper.tailcraft;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.function.Predicate;

/** Syntax and argument checks for /tailcraft, shared by the command, its help and tab completion. */
final class Usage {
    static final String FORCE = "--force";

    private Usage() { }

    static String syntax(String sub) {
        return "/tailcraft " + switch (sub.toLowerCase(Locale.ROOT)) {
            case "add" -> "add <player> <key>";
            case "remove" -> "remove <player> [" + FORCE + "]";
            default -> sub.toLowerCase(Locale.ROOT);
        };
    }

    /** a[0] is a known subcommand; true when the rest of the arguments fit its syntax. */
    static boolean argsOk(String[] a) {
        return switch (a[0].toLowerCase(Locale.ROOT)) {
            case "add" -> a.length == 3;
            case "remove" -> a.length == 2 || a.length == 3 && a[2].equalsIgnoreCase(FORCE);
            default -> a.length == 1;
        };
    }

    static boolean isForce(String[] a) {
        return a.length == 3 && a[0].equalsIgnoreCase("remove") && a[2].equalsIgnoreCase(FORCE);
    }

    /** Subcommands the sender may run, in help order, then "help"; empty when they may run none. */
    static List<String> visible(Predicate<String> hasPerm) {
        List<String> out = new ArrayList<>(Perms.SUBCOMMANDS.stream().filter(s -> hasPerm.test(Perms.forSubcommand(s))).toList());
        if (!out.isEmpty()) out.add("help");
        return out;
    }
}
