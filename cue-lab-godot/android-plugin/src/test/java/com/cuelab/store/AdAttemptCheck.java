package com.cuelab.store;

/** Checks AdAttempt without Android or JUnit (CI: javac + java, see .github/workflows/godot-tests.yml). Exit 1 on
 *  failure. Every report names its ad; shown and earned are told once; an ad ends once, earned beating a later close
 *  or failure (fix brief 24 Dec §1). */
public final class AdAttemptCheck {
    private static int fails = 0;

    private static void check(boolean ok, String what) {
        System.out.println((ok ? "PASS " : "FAIL ") + what);
        if (!ok) fails++;
    }

    public static void main(String[] args) {
        AdAttempt a = new AdAttempt(7, "rewarded");
        check("{\"kind\":\"rewarded\",\"seq\":7,\"result\":\"shown\"}".equals(a.shown()), "shown names the ad: " + a.json("shown"));
        check(a.shown() == null, "shown is told once");
        check("{\"kind\":\"rewarded\",\"seq\":7,\"result\":\"earned\"}".equals(a.earned()), "earned is told when earned");
        check(a.earned() == null, "earned is told once");
        check(a.finish(false).contains("\"result\":\"earned\""), "closed after earning: the end says earned");
        check(a.finish(false) == null && a.finish(true) == null, "a second close or failure is dropped");
        check(a.earned() == null && a.shown() == null, "nothing is told twice, and no shown after the end");

        AdAttempt b = new AdAttempt(8, "rewarded");
        b.shown();
        check(b.finish(false).contains("\"result\":\"closed\""), "shown, closed early: closed");
        check("{\"kind\":\"rewarded\",\"seq\":8,\"result\":\"earned\"}".equals(b.earned()), "a reward the SDK reports after the close is still told (the game pays it once)");
        check(b.earned() == null && b.finish(false) == null, "and told once; the end stays single");
        AdAttempt c = new AdAttempt(9, "rewarded");
        check(c.finish(true).contains("\"result\":\"failed\""), "never shown: failed");
        check(c.finish(false) == null, "a late dismiss after the failure is dropped");
        AdAttempt d = new AdAttempt(10, "interstitial");
        d.shown();
        check(d.finish(false).equals("{\"kind\":\"interstitial\",\"seq\":10,\"result\":\"closed\"}"), "an interstitial closes as closed, with its number");
        AdAttempt e = new AdAttempt(11, "something");
        check(e.json("closed").contains("\"kind\":\"interstitial\""), "an unknown kind never leaks into the JSON");
        System.out.println("AD_ATTEMPT " + (fails == 0 ? "OK" : "FAILED " + fails));
        System.exit(fails == 0 ? 0 : 1);
    }
}
