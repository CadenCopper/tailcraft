package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;

class UsageTest {
    private static String[] a(String... args) {
        return args;
    }

    @Test
    void syntax_namesEveryArgument() {
        assertEquals("/tailcraft add <player> <key>", Usage.syntax("add"));
        assertEquals("/tailcraft remove <player> [--force]", Usage.syntax("remove"));
        assertEquals("/tailcraft help", Usage.syntax("help"));
    }

    @Test
    void argsOk_checksCountAndForceFlag() {
        assertFalse(Usage.argsOk(a("add", "a")));
        assertTrue(Usage.argsOk(a("add", "a", "k")));
        assertTrue(Usage.argsOk(a("remove", "a")));
        assertTrue(Usage.argsOk(a("remove", "a", "--force")));
        assertTrue(Usage.argsOk(a("remove", "a", "--FORCE")));
        assertFalse(Usage.argsOk(a("remove", "--force", "a")));
        assertFalse(Usage.argsOk(a("remove", "a", "--forc")));
        assertFalse(Usage.argsOk(a("list", "x")));
        assertTrue(Usage.argsOk(a("help")));
    }

    @Test
    void isForce_onlyAsThirdRemoveArgument() {
        assertTrue(Usage.isForce(a("remove", "a", "--Force")));
        assertFalse(Usage.isForce(a("remove", "a")));
        assertFalse(Usage.isForce(a("add", "a", "--force")));
    }

    @Test
    void visible_listsPermittedCommandsThenHelp() {
        assertEquals(List.of("invite", "help"), Usage.visible(Set.of("tailcraft.invite")::contains));
        assertEquals(List.of(), Usage.visible(p -> false));
    }
}
