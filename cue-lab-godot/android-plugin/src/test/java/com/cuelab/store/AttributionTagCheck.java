package com.cuelab.store;

/** Plain-Java checks of AttributionTag (tracking brief §3: tag parsing, malformed tags, allowlisted labels). */
public final class AttributionTagCheck {
    static int fails = 0;
    static void check(boolean ok, String what) {
        System.out.println((ok ? "PASS " : "FAIL ") + what);
        if (!ok) fails++;
    }
    static void is(String ref, String want, String what) {
        String got = AttributionTag.parse(ref).toString();
        check(got.equals(want), what + " (" + got + ")");
    }

    public static void main(String[] a) {
        // the link sheet's referrer, as Play hands it over (decoded once by Play: key=value&...)
        is("utm_source=youtube&utm_medium=organic_social&utm_campaign=cue_lab_profile", "youtube/organic_social/cue_lab_profile", "YouTube profile link");
        is("utm_source=tiktok&utm_medium=organic_social&utm_campaign=cue_lab_bank", "tiktok/organic_social/cue_lab_bank", "TikTok clip link");
        is("utm_source=reddit&utm_medium=organic_social&utm_campaign=cue_lab_top_left", "reddit/organic_social/cue_lab_top_left", "Reddit clip link");
        // still %-encoded (a link opened without the referrer= wrapper decoded)
        is("utm_source%3Dyoutube%26utm_medium%3Dorganic_social%26utm_campaign%3Dcue_lab_draw", "none/none/none", "a still-encoded referrer is not guessed at");
        is("utm_source=YouTube&utm_medium=Organic_Social&utm_campaign=CUE_LAB_DRAW", "youtube/organic_social/cue_lab_draw", "case is folded");
        // Play's own organic referrer
        is("utm_source=google-play&utm_medium=organic", "play_store/organic/none", "Play search / browse");
        is("utm_source=(not%20set)&utm_medium=(not%20set)", "play_store/organic/none", "Play's not-set referrer");
        // paid Google Ads (App campaign): gclid or a paid medium from google
        is("gclid=Cj0KCQiA_abc123&utm_campaign=cue_lab_android_install_test_01", "google_ads/paid/cue_lab_android_install_test_01", "Google Ads click with the planned campaign");
        is("gclid=Cj0KCQiA_abc123", "google_ads/paid/none", "Google Ads click without a campaign");
        is("utm_source=google&utm_medium=cpc&utm_campaign=some_other_name", "google_ads/paid/google_ads_campaign", "an unknown Ads campaign name is not passed on");
        // a paid YouTube placement is never an organic profile visit
        is("utm_source=youtube&utm_medium=cpc&utm_campaign=cue_lab_profile", "youtube/paid/cue_lab_profile", "paid medium on YouTube stays paid");
        // unknown and hostile values never pass through
        is("utm_source=evil.example&utm_medium=email&utm_campaign=john_smith_phone_0712", "other/other/other", "unknown source, medium and campaign become other");
        is("utm_source=youtube&utm_campaign=%E0%A4%A", "youtube/none/none", "a malformed escape drops only that field");
        is("utm_source=youtube&utm_source=tiktok", "youtube/none/none", "a repeated key keeps its first value");
        is("", "none/none/none", "empty referrer");
        is(null, "none/none/none", "no referrer");
        StringBuilder big = new StringBuilder("utm_source=youtube&x=");
        for (int i = 0; i < 600; i++) big.append('a');
        is(big.toString(), "none/none/none", "an over-long referrer is ignored");
        is("no_equals_here&&=x&utm_source", "none/none/none", "garbage");
        // a saved result read back (CueLabMetrics' no-backup file): the same labels, nothing new let in
        check(AttributionTag.restore("none", "none", "none").toString().equals("none/none/none"), "a saved none stays none");
        check(AttributionTag.restore("play_store", "organic", "none").toString().equals("play_store/organic/none"), "a saved Play organic install");
        check(AttributionTag.restore("google_ads", "paid", "google_ads_campaign").toString().equals("google_ads/paid/google_ads_campaign"), "a saved Ads install");
        check(AttributionTag.restore("Dmex", "email", "john_smith").toString().equals("none/none/none"), "an edited file cannot inject labels");
        check(AttributionTag.parse("utm_source=reddit&utm_medium=organic_social&utm_campaign=cue_lab_qa").campaign.equals(AttributionTag.QA_CAMPAIGN), "the QA link's campaign is kept (marks build_kind=qa)");
        for (String c : AttributionTag.CAMPAIGNS) check(c.matches("[a-z0-9_]{1,36}"), "campaign label fits an Analytics value: " + c);
        System.out.println(fails == 0 ? "AttributionTagCheck: PASS" : "AttributionTagCheck: " + fails + " FAILED");
        System.exit(fails == 0 ? 0 : 1);
    }
}
