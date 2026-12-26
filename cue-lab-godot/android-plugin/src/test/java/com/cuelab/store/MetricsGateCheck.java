package com.cuelab.store;

import java.util.HashMap;
import java.util.Map;

/** Plain-Java checks of MetricsGate (tracking brief §3: consent denied/granted/withdrawn, test exclusion, allowlists). */
public final class MetricsGateCheck {
    static int fails = 0;
    static void check(boolean ok, String what) {
        System.out.println((ok ? "PASS " : "FAIL ") + what);
        if (!ok) fails++;
    }
    static Map<String, Object> m(Object... kv) {
        Map<String, Object> o = new HashMap<>();
        for (int i = 0; i < kv.length; i += 2) o.put((String) kv[i], kv[i + 1]);
        return o;
    }

    public static void main(String[] a) {
        String all = "11111111111";
        check(!MetricsGate.allowed(false, false, false, false, "", -1), "no configuration: nothing is collected");
        check(!MetricsGate.allowed(true, true, false, false, "", 0), "test harness (Test Lab, monkey, instrumentation): nothing is collected");
        check(!MetricsGate.allowed(true, false, true, false, "", 0), "switched off in Settings: nothing is collected");
        check(MetricsGate.allowed(true, false, false, false, "", 0), "outside the consent regions: collected");
        check(MetricsGate.allowed(true, false, false, false, "", -1), "consent form never answered outside the regions: collected");
        check(!MetricsGate.allowed(true, false, false, true, "", -1), "consent region, form not answered: not collected");
        check(!MetricsGate.allowed(true, false, false, true, "00000000000", 1), "consent region, all purposes refused: not collected");
        check(MetricsGate.allowed(true, false, false, true, all, 1), "consent region, purposes given: collected");
        check(MetricsGate.allowed(true, false, false, true, "10000001000", 1), "purposes 1 and 8 are enough");
        check(!MetricsGate.allowed(true, false, false, true, "01111111111", 1), "no storage (purpose 1): not collected");
        check(!MetricsGate.allowed(true, false, false, false, "1", 1), "gdprApplies=1 with a short consent string: not collected");
        check(!MetricsGate.allowed(true, false, true, true, all, 1), "consent given, then switched off in Settings (withdrawn): not collected");

        check(MetricsGate.adSignals(false, "", 0), "ad signals outside the consent regions");
        check(MetricsGate.adSignals(true, "10000010000", 1), "ad signals with purposes 1 and 7");
        check(!MetricsGate.adSignals(true, "10000001000", 1), "measurement consent (1 and 8) alone gives no ad signals");
        check(!MetricsGate.adSignals(true, "00000010000", 1), "purpose 7 without storage gives no ad signals");
        check(!MetricsGate.adSignals(false, "1", 1), "gdprApplies=1 with a short string: no ad signals");

        check(MetricsGate.validEvent("cl_match_end", m("board", "snooker", "mode", "cpu", "result", "win", "shots", 42)), "a match end");
        check(!MetricsGate.validEvent("match_end", m()), "an event without the cl_ prefix is refused");
        check(!MetricsGate.validEvent("purchase", m("value", 1)), "no hand-made revenue event (the automatic one is used)");
        check(!MetricsGate.validEvent("cl_chat", m("text", "hello there")), "free text (a space) is refused");
        check(!MetricsGate.validEvent("cl_x", m("name", "Dmex-k7q")), "a username-like value (capitals, dash) is refused");
        check(!MetricsGate.validEvent("cl_x", m("room", "AB12CD")), "a room code (capitals) is refused");
        check(!MetricsGate.validEvent("cl_x", m("email", "a@b.co")), "an email is refused");
        check(!MetricsGate.validEvent("cl_x", m("n", -1)), "negative numbers are refused");
        check(!MetricsGate.validEvent("cl_x", m("n", 5_000_000L)), "large numbers (an id or a timestamp) are refused");
        check(!MetricsGate.validEvent("cl_x", m("v", 1.5)), "fractions are refused");
        Map<String, Object> many = new HashMap<>();
        for (int i = 0; i < 11; i++) many.put("k" + i, "v");
        check(!MetricsGate.validEvent("cl_x", many), "more than 10 parameters are refused");
        check(MetricsGate.validUserProperty("acq_source", "youtube"), "acquisition source property");
        check(!MetricsGate.validUserProperty("acq_source", "https://x"), "a URL is not a property value");
        check(!MetricsGate.validUserProperty("player_name", "dmex"), "unknown property names are refused");
        System.out.println(fails == 0 ? "MetricsGateCheck: PASS" : "MetricsGateCheck: " + fails + " FAILED");
        System.exit(fails == 0 ? 0 : 1);
    }
}
