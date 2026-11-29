package dev.cadencopper.tailcraft;

import java.util.Collection;
import java.util.List;
import java.util.Locale;
import java.util.function.Predicate;

final class Completions {
    private Completions() { }

    static List<String> complete(String[] args, Predicate<String> hasPerm, Collection<String> friendNames, Collection<String> onlineNames) {
        if (args.length == 0) return List.of();
        if (args.length == 1) {
            return Usage.visible(hasPerm).stream().filter(s -> startsWith(s, args[0])).toList();
        }
        String perm = Perms.forSubcommand(args[0]);
        if (perm == null || !hasPerm.test(perm)) return List.of();
        String sub = args[0].toLowerCase(Locale.ROOT);
        if (args.length == 3 && sub.equals("remove")) return startsWith(Usage.FORCE, args[2]) ? List.of(Usage.FORCE) : List.of();
        if (args.length != 2) return List.of();
        Collection<String> names = switch (sub) {
            case "add" -> onlineNames;
            case "remove" -> friendNames;
            default -> List.<String>of();
        };
        return names.stream().filter(n -> startsWith(n, args[1])).toList();
    }

    private static boolean startsWith(String s, String prefix) {
        return s.toLowerCase(Locale.ROOT).startsWith(prefix.toLowerCase(Locale.ROOT));
    }
}
