package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.Instant;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class FriendListTest {
    private static Friend f(String name, UUID id) {
        return new Friend(name, id, "nodekey:" + "0".repeat(64), Instant.EPOCH, "console");
    }

    @Test
    void split_putsOnlineFriendsFirstSortedIgnoringCase() {
        UUID a = UUID.randomUUID(), b = UUID.randomUUID(), c = UUID.randomUUID();
        FriendList.Split s = FriendList.split(List.of(f("bob", b), f("Alice", a), f("carol", c)), Set.of(b)::contains);
        assertEquals(List.of("bob"), s.online());
        assertEquals(List.of("Alice", "carol"), s.invited());
    }

    @Test
    void split_noFriends() {
        FriendList.Split s = FriendList.split(List.of(), id -> true);
        assertEquals(List.of(), s.online());
        assertEquals(List.of(), s.invited());
    }
}
