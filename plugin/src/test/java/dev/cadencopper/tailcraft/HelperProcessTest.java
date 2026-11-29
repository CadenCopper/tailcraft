package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class HelperProcessTest {
    @Test
    void nullBinaryNameConstructsAndNeverStarts() {
        org.bukkit.plugin.Plugin plugin = (org.bukkit.plugin.Plugin) java.lang.reflect.Proxy.newProxyInstance(
                getClass().getClassLoader(), new Class<?>[] {org.bukkit.plugin.Plugin.class},
                (proxy, m, a) -> m.getName().equals("getLogger") ? java.util.logging.Logger.getAnonymousLogger() : null);
        HelperProcess h = new HelperProcess(plugin, java.nio.file.Path.of("bin"), null, java.nio.file.Path.of("state"),
                "127.0.0.1:25565", e -> { }, java.util.List::of);
        h.start();
        assertFalse(h.running());
        assertTrue(h.address().isEmpty());
        h.stop();
    }

    @Test
    void backoffDoublesThenCapsAtSixtySeconds() {
        long[] want = {1, 2, 4, 8, 16, 32, 60, 60};
        for (int i = 0; i < want.length; i++) assertEquals(want[i], HelperProcess.backoffSeconds(i));
        assertEquals(60, HelperProcess.backoffSeconds(1000));
    }
}
