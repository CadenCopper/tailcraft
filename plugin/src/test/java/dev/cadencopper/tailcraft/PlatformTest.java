package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Optional;
import org.junit.jupiter.api.Test;

class PlatformTest {
    @Test
    void helperFor_linuxAmd64() {
        for (String arch : new String[] {"amd64", "x86_64"})
            assertEquals(Optional.of("tailcraft-helper-linux-amd64"), Platform.helperFor("Linux", arch));
    }

    @Test
    void helperFor_linuxArm64() {
        for (String arch : new String[] {"aarch64", "arm64"})
            assertEquals(Optional.of("tailcraft-helper-linux-arm64"), Platform.helperFor("Linux", arch));
    }

    @Test
    void helperFor_rejects() {
        assertTrue(Platform.helperFor("Linux", "arm").isEmpty());
        assertTrue(Platform.helperFor("Mac OS X", "aarch64").isEmpty());
        assertTrue(Platform.helperFor("Windows 11", "amd64").isEmpty());
    }
}
