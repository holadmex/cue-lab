package com.cuelab.store;

/** Checks AdAge without Android or JUnit (CI: javac + java, see .github/workflows/godot-tests.yml). Exit 1 on failure. */
public final class AdAgeCheck {
    private static int fails = 0;

    private static void check(boolean ok, String what) {
        System.out.println((ok ? "PASS " : "FAIL ") + what);
        if (!ok) fails++;
    }

    public static void main(String[] args) {
        long t0 = 1_000_000L, min = 60_000L;
        check(!AdAge.stale(true, t0, t0), "an ad just loaded is fresh");
        check(!AdAge.stale(true, t0, t0 + 49 * min), "49 minutes old: still shown");
        check(AdAge.stale(true, t0, t0 + 51 * min), "51 minutes old: replaced before AdMob's hour");
        check(AdAge.stale(true, t0, t0 + 3 * 60 * min), "3 hours old (left in the background): replaced");
        check(!AdAge.stale(false, t0, t0 + 3 * 60 * min), "no ad loaded: nothing to replace");
        check(AdAge.MAX_AGE_MS < 60 * min, "the limit is under an hour");
        System.out.println("AD_AGE " + (fails == 0 ? "OK" : "FAILED " + fails));
        System.exit(fails == 0 ? 0 : 1);
    }
}
