package dev.cadencopper.tailcraft;

import java.util.Locale;
import java.util.Optional;
import java.util.regex.Pattern;

final class NodeKeys {
    private static final Pattern KEY = Pattern.compile("^nodekey:[0-9a-f]{64}$");

    private NodeKeys() {}

    /** Trims and lowercases, then accepts only nodekey: plus 64 hex chars. */
    static Optional<String> normalize(String raw) {
        if (raw == null) return Optional.empty();
        String k = raw.trim().toLowerCase(Locale.ROOT);
        return KEY.matcher(k).matches() ? Optional.of(k) : Optional.empty();
    }
}
