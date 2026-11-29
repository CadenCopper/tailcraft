package dev.cadencopper.tailcraft;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class Versions {
    private static final Pattern V = Pattern.compile("v?(\\d+(?:\\.\\d+)*)(-.+)?");

    private Versions() { }

    /** True if latestTag is a strictly newer release than current. A -suffix sorts below the same release. Unparseable: false. */
    static boolean isNewer(String current, String latestTag) {
        if (current == null || latestTag == null) return false;
        Matcher c = V.matcher(current.strip()), l = V.matcher(latestTag.strip());
        if (!c.matches() || !l.matches()) return false;
        String[] a = c.group(1).split("\\."), b = l.group(1).split("\\.");
        try {
            for (int i = 0; i < Math.max(a.length, b.length); i++) {
                int x = i < a.length ? Integer.parseInt(a[i]) : 0, y = i < b.length ? Integer.parseInt(b[i]) : 0;
                if (x != y) return y > x;
            }
        } catch (NumberFormatException e) { // a part too big for int
            return false;
        }
        return c.group(2) != null && l.group(2) == null;
    }
}
