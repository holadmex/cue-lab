package com.cuelab.store;

/** How old a preloaded ad may get. AdMob treats a loaded interstitial or rewarded ad as stale after about an hour:
 *  shown later, its impression may not be counted (no revenue). CueLabStore replaces an ad at MAX_AGE_MS, a margin
 *  under that hour. Plain Java (no Android), so it is tested on any JDK: src/test/java/.../AdAgeCheck.java. */
final class AdAge {
    static final long MAX_AGE_MS = 50L * 60 * 1000;
    private AdAge() {}

    /** A loaded ad, loaded at loadedAtMs (SystemClock.elapsedRealtime), is too old to show at nowMs. */
    static boolean stale(boolean loaded, long loadedAtMs, long nowMs) {
        return loaded && nowMs - loadedAtMs > MAX_AGE_MS;
    }
}
