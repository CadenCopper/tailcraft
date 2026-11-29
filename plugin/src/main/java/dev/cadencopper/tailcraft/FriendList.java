package dev.cadencopper.tailcraft;

import java.util.Collection;
import java.util.List;
import java.util.UUID;
import java.util.function.Predicate;

/** Friend names for /tailcraft list: who is in the game, then who is invited but not on. */
final class FriendList {
    record Split(List<String> online, List<String> invited) { }

    private FriendList() { }

    static Split split(Collection<Friend> friends, Predicate<UUID> online) {
        List<Friend> sorted = friends.stream().sorted((x, y) -> String.CASE_INSENSITIVE_ORDER.compare(x.name(), y.name())).toList();
        return new Split(sorted.stream().filter(f -> online.test(f.uuid())).map(Friend::name).toList(),
                sorted.stream().filter(f -> !online.test(f.uuid())).map(Friend::name).toList());
    }
}
