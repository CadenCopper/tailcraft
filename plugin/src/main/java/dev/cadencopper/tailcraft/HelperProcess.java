package dev.cadencopper.tailcraft;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Collection;
import java.util.Optional;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;
import java.util.function.Supplier;
import java.util.logging.Level;
import java.util.logging.Logger;
import org.bukkit.plugin.IllegalPluginAccessException;
import org.bukkit.plugin.Plugin;
import org.bukkit.scheduler.BukkitTask;

/** Extracts, runs and restarts the bundled helper. start/stop/spawn run on the main thread; events arrive there too. */
final class HelperProcess {
    private static final long STABLE_NANOS = TimeUnit.SECONDS.toNanos(60);

    private final Plugin plugin;
    private final Logger log;
    private final Path bin, stateDir;
    private final String binName;
    private final String target;
    private final Consumer<HelperProtocol.Event> onEvent;
    private final Supplier<? extends Collection<String>> keys;

    private Process proc;          // guarded by this
    private BufferedWriter stdin;  // guarded by this
    private volatile String address, fullAddress, regionName, regionId;
    private volatile long readyAt; // System.nanoTime of "ready"; 0 while starting or down
    private volatile boolean stopping;
    private int failures;          // main thread
    private BukkitTask restartTask; // main thread

    HelperProcess(Plugin plugin, Path binDir, String binName, Path stateDir, String target,
                  Consumer<HelperProtocol.Event> onEvent, Supplier<? extends Collection<String>> keys) {
        this.plugin = plugin;
        this.log = plugin.getLogger();
        this.binName = binName;
        this.bin = binName == null ? null : binDir.resolve(binName); // null: unsupported platform, never started
        this.stateDir = stateDir;
        this.target = target;
        this.onEvent = onEvent;
        this.keys = keys;
    }

    /** 1, 2, 4 … 32, then 60 s. */
    static long backoffSeconds(int failures) {
        return failures >= 6 ? 60 : 1L << failures;
    }

    void start() {
        if (binName == null) return; // the caller already reported the unsupported platform
        try (InputStream in = plugin.getResource("helper/" + binName)) {
            if (in == null) throw new IOException("helper/" + binName + " is missing from the jar");
            Files.createDirectories(bin.getParent());
            Files.createDirectories(stateDir);
            Files.copy(in, bin, StandardCopyOption.REPLACE_EXISTING); // overwrite a stale binary from an older jar
            if (!bin.toFile().setExecutable(true, true)) throw new IOException("cannot make " + bin + " executable");
        } catch (IOException e) {
            log.severe("Cannot extract the helper, not starting it: " + e.getMessage());
            return;
        }
        spawn();
    }

    private void spawn() {
        restartTask = null;
        if (stopping) return;
        Process p;
        try {
            p = new ProcessBuilder(bin.toString(), "--state-dir", stateDir.toString(), "--target", target).start();
        } catch (IOException e) {
            log.warning("Cannot start the helper: " + e.getMessage());
            exited(null, -1, 0);
            return;
        }
        clearReady();
        long started = System.nanoTime();
        synchronized (this) {
            proc = p;
            stdin = new BufferedWriter(new OutputStreamWriter(p.getOutputStream(), StandardCharsets.UTF_8));
        }
        // A fresh helper knows no keys; the pipe buffers these until its control loop starts after "ready".
        for (String k : keys.get()) send(HelperProtocol.add(k));

        daemon("stderr", () -> {
            // Must keep draining: a full stderr pipe would block tailcat's logging and freeze the gate.
            try (BufferedReader r = reader(p.getErrorStream())) {
                for (String line; (line = r.readLine()) != null; ) log.fine("helper: " + line);
            } catch (IOException ignored) { }
        });
        daemon("stdout", () -> {
            try (BufferedReader r = reader(p.getInputStream())) {
                for (String line; (line = r.readLine()) != null; ) {
                    Optional<HelperProtocol.Event> ev = HelperProtocol.parse(line);
                    if (ev.isEmpty()) {
                        log.warning("Unparseable helper output: " + line);
                        continue;
                    }
                    if (ev.get().type().equals("ready")) {
                        address = ev.get().fields().get("address");
                        fullAddress = ev.get().fields().get("fullAddress");
                        regionName = ev.get().fields().getOrDefault("regionName", "");
                        regionId = ev.get().fields().getOrDefault("region", "");
                        readyAt = System.nanoTime();
                    }
                    onMain(() -> onEvent.accept(ev.get()));
                }
            } catch (IOException ignored) { }
            int code;
            try {
                code = p.waitFor();
            } catch (InterruptedException e) {
                return;
            }
            long up = System.nanoTime() - started;
            onMain(() -> exited(p, code, up));
        });
    }

    private void exited(Process p, int code, long upNanos) {
        if (stopping) return;
        synchronized (this) {
            if (p != null && proc != p) return;
            proc = null;
            stdin = null;
        }
        clearReady();
        if (upNanos >= STABLE_NANOS) failures = 0;
        long delay = backoffSeconds(failures++);
        log.warning("Helper exited (code " + code + "); restarting in " + delay + " s");
        restartTask = plugin.getServer().getScheduler().runTaskLater(plugin, this::spawn, delay * 20);
    }

    /** No-op with a warning if the helper is not running. */
    synchronized void send(String line) {
        if (stdin == null || !proc.isAlive()) {
            log.warning("Helper not running; dropped " + line);
            return;
        }
        log.info("helper <- " + line);
        try {
            stdin.write(line);
            stdin.write('\n');
            stdin.flush();
        } catch (IOException e) {
            log.warning("Write to helper failed: " + e.getMessage());
        }
    }

    synchronized boolean running() {
        return proc != null && proc.isAlive();
    }

    private void clearReady() {
        address = null;
        fullAddress = null;
        regionName = regionId = null;
        readyAt = 0;
    }

    /** Nanoseconds since the current helper said ready; empty while it is starting or down. */
    Optional<Long> uptimeNanos() { return running() && readyAt != 0 ? Optional.of(System.nanoTime() - readyAt) : Optional.empty(); }

    /** "name" and "id" of the relay region, once ready. */
    Optional<String[]> region() { return regionId == null || regionId.isEmpty() ? Optional.empty() : Optional.of(new String[]{regionName, regionId}); }

    Optional<String> address() { return Optional.ofNullable(address); }

    Optional<String> fullAddress() { return Optional.ofNullable(fullAddress); }

    /** Shutdown line, close stdin, wait 5 s, then kill. Never restarts. */
    void stop() {
        stopping = true;
        if (restartTask != null) restartTask.cancel();
        Process p;
        synchronized (this) {
            p = proc;
            if (p == null) return;
            try {
                stdin.write(HelperProtocol.shutdown());
                stdin.write('\n');
                stdin.close();
            } catch (IOException ignored) { }
            proc = null;
            stdin = null;
        }
        try {
            if (!p.waitFor(5, TimeUnit.SECONDS)) p.destroyForcibly().waitFor(5, TimeUnit.SECONDS); // no overlap on the state dir
        } catch (InterruptedException e) {
            p.destroyForcibly();
            Thread.currentThread().interrupt();
        }
    }

    private void onMain(Runnable r) {
        try {
            plugin.getServer().getScheduler().runTask(plugin, r);
        } catch (IllegalPluginAccessException ignored) { } // plugin disabled: nothing left to deliver to
    }

    private static BufferedReader reader(InputStream in) {
        return new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8));
    }

    private void daemon(String name, Runnable r) {
        Thread t = new Thread(r, "TailCraft-helper-" + name);
        t.setDaemon(true);
        t.setUncaughtExceptionHandler((th, e) -> log.log(Level.SEVERE, th.getName() + " died", e));
        t.start();
    }
}
