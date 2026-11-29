package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import org.junit.jupiter.api.Test;

class VersionsTest {
    @Test void newerNumericallyNotLexically() { assertTrue(Versions.isNewer("0.2.0", "v0.10.0")); }
    @Test void sameIsNotNewer() { assertFalse(Versions.isNewer("0.2.0", "v0.2.0")); }
    @Test void prereleaseOfNextIsNewer() { assertTrue(Versions.isNewer("0.2.0", "v0.2.1-rc.1")); }
    @Test void prereleaseOfSameIsOlder() { assertFalse(Versions.isNewer("0.2.1", "v0.2.1-rc.1")); }
    @Test void garbageIsFalse() {
        assertFalse(Versions.isNewer("0.2.0", "garbage"));
        assertFalse(Versions.isNewer("junk", "v1.0.0"));
        assertFalse(Versions.isNewer("0.2.0", null));
    }
}
