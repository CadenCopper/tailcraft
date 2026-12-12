package dev.cadencopper.tailcraft;

import java.util.regex.Pattern;

final class InviteBuilder {
    private static final Pattern SAFE = Pattern.compile("^[A-Za-z0-9._:][A-Za-z0-9._:-]*$"); // same rule as join.ps1 Test-TailcatAddress; no leading -

    // https only; excludes ' " ` whitespace ; $ ( ) and \ so the URL cannot leave the PowerShell quotes.
    private static final Pattern SAFE_URL = Pattern.compile("^https://[A-Za-z0-9._~:/?#\\[\\]@!&*+,=%-]+$");

    private InviteBuilder() {}

    static boolean isSafeScriptUrl(String s) {
        return s != null && SAFE_URL.matcher(s).matches();
    }

    /** True for a gist link, which 0.x configs used before the friend scripts shipped with each release. */
    static boolean isGistUrl(String s) {
        return s != null && (s.startsWith("https://gist.github.com/") || s.startsWith("https://gist.githubusercontent.com/"));
    }

    /** The configured script URL, or when empty this plugin version's release asset, so friends get the script that matches the server. */
    static String scriptUrl(String configured, String version, String file) {
        return configured.isEmpty() ? "https://github.com/CadenCopper/tailcraft/releases/download/v" + version + "/" + file : configured;
    }

    /** The plain-language friend page for this version, sent along with the invite. */
    static String guideUrl(String version) {
        return "https://github.com/CadenCopper/tailcraft/blob/v" + version + "/docs/FRIENDS.md";
    }

    static boolean isSafeAddress(String s) {
        return s != null && SAFE.matcher(s).matches();
    }

    /** The address goes inside PowerShell single quotes, so anything outside the safe set is refused. */
    static String oneLiner(String scriptUrl, String address) {
        if (!isSafeScriptUrl(scriptUrl)) throw new IllegalArgumentException("unsafe script url: " + scriptUrl);
        if (!isSafeAddress(address)) throw new IllegalArgumentException("unsafe address: " + address);
        return "irm '" + scriptUrl + "' | iex; Join-TailCraft -Address '" + address + "'";
    }

    static String unixOneLiner(String scriptUrl, String address) {
        if (!isSafeScriptUrl(scriptUrl)) throw new IllegalArgumentException("unsafe script url: " + scriptUrl);
        if (!isSafeAddress(address)) throw new IllegalArgumentException("unsafe address: " + address);
        return "curl -fsSL '" + scriptUrl + "' | bash -s -- '" + address + "'";
    }

    static String txtRecord(String dnsName, String fullAddress) {
        return dnsName + ". 300 IN TXT \"tailcat=" + fullAddress + "\"";
    }
}
