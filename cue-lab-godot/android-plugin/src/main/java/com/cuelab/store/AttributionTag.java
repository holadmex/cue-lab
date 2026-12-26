package com.cuelab.store;

import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/**
 * The install source from a Google Play install referrer, reduced to allowlisted labels (tracking brief §2: "never
 * send raw referrer strings"; "keep attribution labels allowlisted"). Plain Java, no Android types, so CI checks it
 * with javac alone (AttributionTagCheck).
 *
 * <p>source: youtube, tiktok, reddit, google_ads (a gclid or utm_source=google with a paid medium), play_store (Play's
 * own "google-play" / "(not set)" organic referrer), other (an unknown tag), none (empty or unreadable).
 * medium: organic_social, paid, organic, referral, other, none. campaign: one of the known link-sheet tags
 * (marketing/Cue-Lab-tracked-links.csv), "other" for any other well-formed tag, "none" when absent.
 */
public final class AttributionTag {
    public final String source;
    public final String medium;
    public final String campaign;

    static final Set<String> SOURCES = new HashSet<>(Arrays.asList("youtube", "tiktok", "reddit"));
    /** The campaign tags of marketing/Cue-Lab-tracked-links.csv (21 links: 3 platforms x 7 tags) and the planned
     *  Google App campaign name (marketing/Cue-Lab-install-tracking.md). A new tag must be added here first. */
    static final Set<String> CAMPAIGNS = new HashSet<>(Arrays.asList(
            "cue_lab_profile", "cue_lab_position_play", "cue_lab_draw", "cue_lab_follow", "cue_lab_snooker",
            "cue_lab_bank", "cue_lab_top_left", "cue_lab_android_install_test_01", "cue_lab_qa"));
    /** Installs from a link tagged with this campaign (Play test-track checks) are marked build_kind=qa. */
    public static final String QA_CAMPAIGN = "cue_lab_qa";
    public static final String PLAY_STORE = "com.android.vending";
    static final int MAX_LEN = 512;   // a Play referrer is short; anything longer is not one of ours

    private AttributionTag(String s, String m, String c) { source = s; medium = m; campaign = c; }

    public static final AttributionTag NONE = new AttributionTag("none", "none", "none");

    public static AttributionTag parse(String referrer) {
        if (referrer == null) return NONE;
        String r = referrer.trim();
        if (r.isEmpty() || r.length() > MAX_LEN) return NONE;
        Map<String, String> q = new HashMap<>();
        for (String part : r.split("&")) {
            int eq = part.indexOf('=');
            if (eq <= 0) continue;
            String k = decode(part.substring(0, eq));
            String v = decode(part.substring(eq + 1));
            if (k == null || v == null) continue;
            k = k.trim().toLowerCase();
            if (!q.containsKey(k)) q.put(k, v.trim().toLowerCase());   // the first value of a repeated key
        }
        String src = q.get("utm_source");
        String med = q.get("utm_medium");
        String camp = q.get("utm_campaign");
        boolean gclid = q.containsKey("gclid") || q.containsKey("gbraid") || q.containsKey("wbraid");
        String medium = mediumOf(med);
        String source;
        if (gclid || ("google".equals(src) && "paid".equals(medium))) {
            source = "google_ads";
            medium = "paid";
        } else if (src == null || src.isEmpty()) {
            source = "none";
        } else if (src.equals("google-play") || src.equals("(not set)") || src.equals("(not%20set)")) {
            source = "play_store";
            if (medium.equals("none")) medium = "organic";
        } else if (SOURCES.contains(src)) {
            source = src;
        } else {
            source = "other";
        }
        String campaign;
        if (camp == null || camp.isEmpty() || camp.equals("(not set)")) campaign = "none";
        else if (CAMPAIGNS.contains(camp)) campaign = camp;
        else campaign = "other";
        if (source.equals("google_ads") && campaign.equals("other")) campaign = "google_ads_campaign";
        return new AttributionTag(source, medium, campaign);
    }

    static String mediumOf(String m) {
        if (m == null || m.isEmpty() || m.equals("(not set)")) return "none";
        switch (m) {
            case "organic_social": case "social": return "organic_social";
            case "cpc": case "ppc": case "paid": case "paid_social": case "cpi": case "display": case "video": return "paid";
            case "organic": return "organic";
            case "referral": return "referral";
            default: return "other";
        }
    }

    private static String decode(String s) {
        try {
            String d = URLDecoder.decode(s, StandardCharsets.UTF_8.name());
            return d.length() > 100 ? null : d;
        } catch (Exception e) {
            return null;   // malformed %-escapes: the field is dropped, never passed on
        }
    }

    static final Set<String> ALL_SOURCES = new HashSet<>(Arrays.asList("youtube", "tiktok", "reddit", "google_ads", "play_store", "other", "none"));
    static final Set<String> ALL_MEDIUMS = new HashSet<>(Arrays.asList("organic_social", "paid", "organic", "referral", "other", "none"));

    /** Labels saved earlier by this class, read back; anything outside the vocabulary becomes "none". */
    public static AttributionTag restore(String source, String medium, String campaign) {
        String s = ALL_SOURCES.contains(source) ? source : "none";
        String m = ALL_MEDIUMS.contains(medium) ? medium : "none";
        String c = campaign != null && (CAMPAIGNS.contains(campaign) || campaign.equals("other") || campaign.equals("none")
                || campaign.equals("google_ads_campaign")) ? campaign : "none";
        return new AttributionTag(s, m, c);
    }

    public boolean paid() { return medium.equals("paid"); }

    @Override public String toString() { return source + "/" + medium + "/" + campaign; }
}
