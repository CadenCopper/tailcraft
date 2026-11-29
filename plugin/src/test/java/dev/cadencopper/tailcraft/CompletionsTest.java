package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;

class CompletionsTest {
    private static List<String> c(java.util.function.Predicate<String> perm, List<String> friends, List<String> online, String... args) {
        return Completions.complete(args, perm, friends, online);
    }

    @Test
    void firstArg_filtersByPermissionAndPrefix() {
        var perm = (java.util.function.Predicate<String>) Set.of("tailcraft.list", "tailcraft.status")::contains;
        assertEquals(List.of("status"), c(perm, List.of(), List.of(), "s"));
        assertEquals(List.of("list", "status", "help"), c(perm, List.of(), List.of(), ""));
    }

    @Test
    void remove_offersForceAfterTheName() {
        assertEquals(List.of("--force"), c(x -> true, List.of("Alice"), List.of(), "remove", "Alice", ""));
        assertEquals(List.of(), c(x -> true, List.of("Alice"), List.of(), "remove", "Alice", "x"));
    }

    @Test
    void remove_completesFriendNamesCaseInsensitive() {
        assertEquals(List.of("Bob"), c(x -> true, List.of("Alice", "Bob"), List.of(), "remove", "b"));
    }

    @Test
    void add_completesOnlinePlayersThenNothing() {
        assertEquals(List.of("Alice"), c(x -> true, List.of(), List.of("Alice"), "add", "a"));
        assertEquals(List.of(), c(x -> true, List.of(), List.of("Alice"), "add", "Alice", ""));
    }

    @Test
    void noPermission_noCompletions() {
        assertEquals(List.of(), c(x -> false, List.of("a"), List.of("a"), ""));
        assertEquals(List.of(), c(x -> false, List.of("a"), List.of("a"), "remove", ""));
        assertEquals(List.of(), c(x -> false, List.of("a"), List.of("a"), "add", ""));
    }
}
