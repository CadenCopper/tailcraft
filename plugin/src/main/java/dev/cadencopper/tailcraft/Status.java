package dev.cadencopper.tailcraft;

/** Formatting for /tailcraft status. */
final class Status {
    private Status() { }

    /** "2d 3h", "3h 12m", "4m 5s" or "9s": the two largest units. */
    static String uptime(long nanos) {
        long s = nanos / 1_000_000_000L;
        if (s >= 86400) return s / 86400 + "d " + s % 86400 / 3600 + "h";
        if (s >= 3600) return s / 3600 + "h " + s % 3600 / 60 + "m";
        if (s >= 60) return s / 60 + "m " + s % 60 + "s";
        return s + "s";
    }
}
