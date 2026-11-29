package dev.cadencopper.tailcraft;

import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

/** What a keys.yml reload changes. Players are compared by UUID, so rotating a friend's key does not revoke them. */
record RegistryDiff(List<String> addedKeys, List<String> removedKeys, List<UUID> revoked) {
    static RegistryDiff of(List<Friend> old, List<Friend> now) {
        Set<String> oldKeys = old.stream().map(Friend::nodeKey).collect(Collectors.toSet());
        Set<String> newKeys = now.stream().map(Friend::nodeKey).collect(Collectors.toSet());
        Set<UUID> newIds = now.stream().map(Friend::uuid).collect(Collectors.toSet());
        return new RegistryDiff(
                newKeys.stream().filter(k -> !oldKeys.contains(k)).sorted().toList(),
                oldKeys.stream().filter(k -> !newKeys.contains(k)).sorted().toList(),
                old.stream().map(Friend::uuid).filter(u -> !newIds.contains(u)).distinct().toList());
    }

    String summary() {
        return addedKeys.isEmpty() && removedKeys.isEmpty() ? "" : "keys.yml (+" + addedKeys.size() + " -" + removedKeys.size() + ")";
    }
}
