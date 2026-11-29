package dev.cadencopper.tailcraft;

import java.time.Instant;
import java.util.UUID;

record Friend(String name, UUID uuid, String nodeKey, Instant added, String addedBy) {}
