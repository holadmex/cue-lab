package com.cuelab.store;

/** Checks AdSlot without Android or JUnit (CI: javac + java, see .github/workflows/godot-tests.yml). Exit 1 on
 *  failure. One ad at a time; an attempt frees only its own hold; the game's release of a lost attempt frees only that
 *  attempt, so the next ad can show, and a late or repeated end of the released one never frees a newer ad
 *  (recheck 26 Dec §1). */
public final class AdSlotCheck {
    private static int fails = 0;

    private static void check(boolean ok, String what) {
        System.out.println((ok ? "PASS " : "FAIL ") + what);
        if (!ok) fails++;
    }

    public static void main(String[] args) {
        AdSlot s = new AdSlot();
        check(!s.busy() && s.lastSeq() == 0, "empty at first");
        AdAttempt a = s.start("interstitial");
        check(a != null && a.seq == 1 && s.busy() && s.lastSeq() == 1, "an attempt holds the slot and is numbered 1");
        check(s.start("rewarded") == null && s.lastSeq() == 1, "a second while it is up is refused, and not numbered");
        check(s.end(a) && !s.busy(), "its own end frees the slot");
        check(!s.end(a), "a repeated end frees nothing more");

        // lost close callback: the game releases it, the next ad shows
        AdAttempt b = s.start("interstitial");
        check(!s.release(b.seq + 1) && s.busy(), "releasing another number frees nothing");
        check(s.release(b.seq) && !s.busy(), "the game releases the lost attempt: free");
        check(!s.release(b.seq), "a repeated release frees nothing more");
        AdAttempt c = s.start("rewarded");
        check(c != null && c.seq == 3 && s.busy(), "the next ad starts after the release");
        check(!s.end(b) && s.busy(), "the released attempt's late close does not free the newer ad");
        check(!s.end(b) && s.busy(), "nor does a duplicated late close");
        check(!s.release(b.seq) && s.busy(), "nor a late release of the old number");
        check(s.end(c) && !s.busy(), "the newer ad's own end frees it");
        check(!s.end(null), "no attempt: nothing");
        if (fails > 0) {
            System.out.println("AdSlotCheck failures=" + fails);
            System.exit(1);
        }
        System.out.println("AdSlotCheck failures=0");
    }
}
