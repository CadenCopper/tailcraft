package dev.cadencopper.tailcraft;

import java.util.Optional;

final class Platform {
    private Platform() { }

    /** The bundled helper binary for this OS and CPU, or empty when none is shipped. */
    static Optional<String> helperFor(String osName, String osArch) {
        if (!"Linux".equalsIgnoreCase(osName)) return Optional.empty();
        return switch (osArch) {
            case "amd64", "x86_64" -> Optional.of("tailcraft-helper-linux-amd64");
            case "aarch64", "arm64" -> Optional.of("tailcraft-helper-linux-arm64");
            default -> Optional.empty();
        };
    }
}
