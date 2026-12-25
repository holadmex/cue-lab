package com.cuelab.store;

/** One ad CueLabStore shows: its number (seq) and a single end. Every event the game hears about it names the seq,
 *  so a late or repeated report can never pay a different request (fix brief 24 Dec §1). "shown" and "earned" are
 *  told once each, and only one of closed / failed / earned ends it. Plain Java (no Android), so it is tested on any
 *  JDK: src/test/java/.../AdAttemptCheck.java. */
final class AdAttempt {
    final int seq;
    final String kind;
    private boolean shown, earned, finished;

    AdAttempt(int seq, String kind) {
        this.seq = seq;
        this.kind = kind;
    }

    /** The ad is on screen: the JSON to send once, else null. */
    synchronized String shown() {
        if (shown || finished) return null;
        shown = true;
        return json("shown");
    }

    /** The player earned the reward: the JSON to send once, else null. Told even after the close (an SDK may report
     *  them in either order); the game pays a settled attempt's late reward once. */
    synchronized String earned() {
        if (earned) return null;
        earned = true;
        return json("earned");
    }

    /** The end: "earned" when the reward came first, else "failed" (it could not show) or "closed". Null after the first. */
    synchronized String finish(boolean failed) {
        if (finished) return null;
        finished = true;
        return json(earned ? "earned" : failed ? "failed" : "closed");
    }

    synchronized boolean finished() {
        return finished;
    }

    String json(String result) {
        return "{\"kind\":\"" + ("rewarded".equals(kind) ? "rewarded" : "interstitial") + "\",\"seq\":" + seq + ",\"result\":\"" + result + "\"}";
    }
}
