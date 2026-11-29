package dev.cadencopper.tailcraft;

import com.google.gson.JsonParser;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.logging.Level;
import java.util.logging.Logger;

/** Asks GitHub for the latest release tag. Notify only: nothing is ever downloaded. */
final class UpdateChecker {
    static final URI LATEST = URI.create("https://api.github.com/repos/CadenCopper/tailcraft/releases/latest");

    private final String current;
    private final URI api;
    private final HttpClient client;
    private final Logger log;
    private volatile String newer; // cached tag, null if none

    UpdateChecker(String currentVersion, URI latestReleaseApi, HttpClient client, Logger log) {
        this.current = currentVersion;
        this.api = latestReleaseApi;
        this.client = client;
        this.log = log;
    }

    /** Never fails: any problem is empty and logged at FINE. Present means the tag read, newer or not. */
    CompletableFuture<Optional<String>> check() {
        HttpRequest req = HttpRequest.newBuilder(api).timeout(Duration.ofSeconds(10))
                .header("Accept", "application/vnd.github+json").header("User-Agent", "TailCraft/" + current).GET().build();
        return client.sendAsync(req, HttpResponse.BodyHandlers.ofString()).thenApply(r -> {
            if (r.statusCode() != 200) {
                log.fine("Update check: HTTP " + r.statusCode());
                return Optional.<String>empty();
            }
            String tag = JsonParser.parseString(r.body()).getAsJsonObject().get("tag_name").getAsString();
            newer = Versions.isNewer(current, tag) ? tag : null;
            return Optional.of(tag);
        }).exceptionally(e -> {
            log.log(Level.FINE, "Update check failed", e);
            return Optional.empty();
        });
    }

    Optional<String> latestNewer() { return Optional.ofNullable(newer); }
}
