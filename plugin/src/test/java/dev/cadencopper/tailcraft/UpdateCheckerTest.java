package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.*;

import com.sun.net.httpserver.HttpServer;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Optional;
import java.util.logging.Logger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

class UpdateCheckerTest {
    private HttpServer server;

    @AfterEach void stop() { if (server != null) server.stop(0); }

    private UpdateChecker serve(int status, String body, long sleepMs) throws Exception {
        server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        server.createContext("/", ex -> {
            try { Thread.sleep(sleepMs); } catch (InterruptedException ignored) { }
            byte[] b = body.getBytes(StandardCharsets.UTF_8);
            try {
                ex.sendResponseHeaders(status, b.length);
                ex.getResponseBody().write(b);
            } catch (java.io.IOException ignored) { }
            ex.close();
        });
        server.start();
        return new UpdateChecker("0.1.0", URI.create("http://127.0.0.1:" + server.getAddress().getPort() + "/"),
                HttpClient.newHttpClient(), Logger.getAnonymousLogger());
    }

    @Test void okReturnsTagAndCachesIt() throws Exception {
        UpdateChecker c = serve(200, "{\"tag_name\":\"v9.9.9\"}", 0);
        assertEquals(Optional.of("v9.9.9"), c.check().get());
        assertEquals(Optional.of("v9.9.9"), c.latestNewer());
    }

    @Test void olderTagIsNotCachedAsNewer() throws Exception {
        UpdateChecker c = serve(200, "{\"tag_name\":\"v0.1.0\"}", 0);
        c.check().get();
        assertEquals(Optional.empty(), c.latestNewer());
    }

    @Test void notFoundIsEmpty() throws Exception { assertEquals(Optional.empty(), serve(404, "{}", 0).check().get()); }

    @Test void badJsonIsEmpty() throws Exception { assertEquals(Optional.empty(), serve(200, "not json", 0).check().get()); }

    @Test void slowServerIsEmptyWithinTwelveSeconds() throws Exception {
        UpdateChecker c = serve(200, "{\"tag_name\":\"v9.9.9\"}", 15_000);
        assertEquals(Optional.empty(), c.check().get(12, java.util.concurrent.TimeUnit.SECONDS));
    }
}
