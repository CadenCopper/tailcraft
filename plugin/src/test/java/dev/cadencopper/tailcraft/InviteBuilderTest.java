package dev.cadencopper.tailcraft;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class InviteBuilderTest {
    @Test
    void oneLiner() {
        assertEquals("irm 'https://example.com/dl/join.ps1' | iex; Join-TailCraft -Address 'mc.example.com'",
                InviteBuilder.oneLiner("https://example.com/dl/join.ps1", "mc.example.com"));
    }

    @Test
    void rejectsUnsafeAddress() {
        for (String bad : new String[] {"a'b", "a b", "a;b", "a`b", "a\"b", "", null, "-x", "--bind=0.0.0.0", "tc\n"}) {
            assertThrows(IllegalArgumentException.class, () -> InviteBuilder.oneLiner("https://x/j.ps1", bad), String.valueOf(bad));
        }
    }

    @Test
    void txtRecord() {
        assertEquals("mc.example.com. 300 IN TXT \"tailcat=tcFULL\"",
                InviteBuilder.txtRecord("mc.example.com", "tcFULL"));
    }

    @Test
    void gistUrl() {
        assertTrue(InviteBuilder.isGistUrl("https://gist.githubusercontent.com/someone/abc/raw/join.ps1"));
        assertTrue(InviteBuilder.isGistUrl("https://gist.github.com/someone/abc"));
        assertFalse(InviteBuilder.isGistUrl(InviteBuilder.scriptUrl("", "1.0.2", "join.ps1")));
        assertFalse(InviteBuilder.isGistUrl("https://example.com/gist.github.com/join.ps1"));
        assertFalse(InviteBuilder.isGistUrl(""));
        assertFalse(InviteBuilder.isGistUrl(null));
    }

    @Test
    void scriptUrlValidation() {
        assertTrue(InviteBuilder.isSafeScriptUrl("https://example.com/dl/join.ps1"));
        for (String bad : new String[] {"http://x/j.ps1", "https://x/a'b", "https://x/a b", "https://x/a;b",
                "https://x/a`b", "https://x/$(id)", "https://x/j.ps1\n", "https://x/a\"b", "", null}) {
            assertThrows(IllegalArgumentException.class, () -> InviteBuilder.oneLiner(bad, "host.example.com"), String.valueOf(bad));
        }
    }

    @Test
    void unixOneLiner() {
        assertEquals("curl -fsSL 'https://example.com/dl/join.sh' | bash -s -- 'tcAbC'",
                InviteBuilder.unixOneLiner("https://example.com/dl/join.sh", "tcAbC"));
        assertThrows(IllegalArgumentException.class, () -> InviteBuilder.unixOneLiner("https://x/j.sh", "a'b"));
        assertThrows(IllegalArgumentException.class, () -> InviteBuilder.unixOneLiner("http://x", "tcAbC"));
    }

    @Test
    void scriptUrl_defaultsToThisVersionsRelease() {
        assertEquals("https://github.com/CadenCopper/tailcraft/releases/download/v1.0.0/join.ps1",
                InviteBuilder.scriptUrl("", "1.0.0", "join.ps1"));
        assertEquals("https://example.com/dl/join.sh", InviteBuilder.scriptUrl("https://example.com/dl/join.sh", "1.0.0", "join.sh"));
        assertTrue(InviteBuilder.isSafeScriptUrl(InviteBuilder.scriptUrl("", "1.0.0", "join.sh")));
    }

    @Test
    void guideUrl_pointsAtThisVersionsFriendPage() {
        assertEquals("https://github.com/CadenCopper/tailcraft/blob/v1.0.0/docs/FRIENDS.md", InviteBuilder.guideUrl("1.0.0"));
    }
}
