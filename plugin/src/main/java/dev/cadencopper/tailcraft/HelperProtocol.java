package dev.cadencopper.tailcraft;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;

final class HelperProtocol {
    record Event(String type, Map<String, String> fields) {}

    private HelperProtocol() {}

    static String add(String key) { return keyed("add", key); }
    static String remove(String key) { return keyed("remove", key); }
    static String disconnect(String key) { return keyed("disconnect", key); }

    static String shutdown() {
        JsonObject o = new JsonObject();
        o.addProperty("op", "shutdown");
        return o.toString();
    }

    private static String keyed(String op, String key) {
        JsonObject o = new JsonObject();
        o.addProperty("op", op);
        o.addProperty("key", key);
        return o.toString();
    }

    /** Empty for bad JSON, non-objects, or a missing/non-string "event". Unknown events are returned. */
    static Optional<Event> parse(String line) {
        if (line == null) return Optional.empty();
        JsonElement root;
        try {
            root = JsonParser.parseString(line);
        } catch (RuntimeException e) {
            return Optional.empty();
        }
        if (!root.isJsonObject()) return Optional.empty();
        Map<String, String> fields = new LinkedHashMap<>();
        for (var e : root.getAsJsonObject().entrySet()) {
            JsonElement v = e.getValue();
            if (v.isJsonPrimitive() && v.getAsJsonPrimitive().isString()) fields.put(e.getKey(), v.getAsString());
        }
        String type = fields.remove("event");
        return type == null ? Optional.empty() : Optional.of(new Event(type, fields));
    }
}
