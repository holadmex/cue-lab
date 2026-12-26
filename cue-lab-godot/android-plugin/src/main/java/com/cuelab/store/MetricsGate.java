package com.cuelab.store;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * When Cue Lab may send usage statistics, and what it may send (tracking brief §2). Plain Java, checked in CI with
 * javac alone (MetricsGateCheck).
 *
 * <p>Collection needs all of: a Firebase configuration in this build (never in an editor or unconfigured local
 * build), no automated test harness (Firebase Test Lab, a monkey or instrumentation run), the player has not
 * switched usage statistics off in Settings, and where Google's consent form applies (EEA, UK, Switzerland) the
 * player's choice there allows storage (TCF purpose 1) and content measurement (purpose 8 or 9). Ad personalisation
 * is never granted by this measurement.
 */
public final class MetricsGate {
    private MetricsGate() {}

    public static boolean allowed(boolean configured, boolean testHarness, boolean optedOut, boolean consentRequired,
                                  String tcfPurposeConsents, int gdprApplies) {
        if (!configured || testHarness || optedOut) return false;
        boolean gdpr = consentRequired || gdprApplies == 1;
        if (!gdpr) return true;
        return purpose(tcfPurposeConsents, 1) && (purpose(tcfPurposeConsents, 8) || purpose(tcfPurposeConsents, 9));
    }

    /**
     * Consent Mode ad_storage / ad_user_data (only ever asked once {@link #allowed} is true): outside consent regions
     * yes; inside them only with storage (purpose 1) and ad measurement (purpose 7), Google's TCF mapping.
     */
    public static boolean adSignals(boolean consentRequired, String tcfPurposeConsents, int gdprApplies) {
        boolean gdpr = consentRequired || gdprApplies == 1;
        if (!gdpr) return true;
        return purpose(tcfPurposeConsents, 1) && purpose(tcfPurposeConsents, 7);
    }

    /** TCF v2 IABTCF_PurposeConsents: a string of 0/1, purpose n at index n-1. Missing or short: not given. */
    static boolean purpose(String consents, int n) {
        return consents != null && consents.length() >= n && consents.charAt(n - 1) == '1';
    }

    static final Pattern EVENT = Pattern.compile("cl_[a-z0-9_]{1,36}");
    static final Pattern KEY = Pattern.compile("[a-z][a-z0-9_]{0,23}");
    static final Pattern LABEL = Pattern.compile("[a-z0-9_]{1,36}");
    static final Set<String> USER_PROPERTIES = new HashSet<>(Arrays.asList("acq_source", "acq_medium", "acq_campaign", "build_kind"));
    static final int MAX_PARAMS = 10;
    static final long MAX_NUMBER = 1_000_000L;

    /** Only Cue Lab's own cl_ events with short label or small whole-number values: no free text can pass. */
    public static boolean validEvent(String name, Map<String, Object> params) {
        if (name == null || !EVENT.matcher(name).matches()) return false;
        if (params == null) return true;
        if (params.size() > MAX_PARAMS) return false;
        for (Map.Entry<String, Object> e : params.entrySet()) {
            if (e.getKey() == null || !KEY.matcher(e.getKey()).matches()) return false;
            Object v = e.getValue();
            if (v instanceof String) {
                if (!LABEL.matcher((String) v).matches()) return false;
            } else if (v instanceof Integer || v instanceof Long) {
                long n = ((Number) v).longValue();
                if (n < 0 || n > MAX_NUMBER) return false;
            } else {
                return false;
            }
        }
        return true;
    }

    public static boolean validUserProperty(String name, String value) {
        return name != null && USER_PROPERTIES.contains(name) && value != null && LABEL.matcher(value).matches();
    }
}
