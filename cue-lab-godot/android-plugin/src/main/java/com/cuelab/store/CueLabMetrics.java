package com.cuelab.store;

import android.app.Activity;
import android.app.ActivityManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;

import com.android.installreferrer.api.InstallReferrerClient;
import com.android.installreferrer.api.InstallReferrerStateListener;
import com.android.installreferrer.api.ReferrerDetails;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.analytics.FirebaseAnalytics;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;

/**
 * Firebase Analytics and the Play Install Referrer for Cue Lab (tracking brief §2).
 *
 * <ul>
 * <li>Firebase starts only when this build carries a configuration (manifest meta-data cuelab.firebase.*, written by
 *     the export plugin from the uncommitted firebase.local.cfg). Without one every call is a no-op: the editor, local
 *     builds and iOS run as before.</li>
 * <li>Collection is off in the manifest until {@link #applyConsent} decides (MetricsGate): consent form, Settings
 *     switch, test harness. Ad personalisation is always denied.</li>
 * <li>The install referrer is read once per installation, off the main path, with at most READ_TRIES attempts over
 *     launches (5 s and 30 s apart within one). Only allowlisted labels (AttributionTag) are kept, in no-backup
 *     storage so a reinstall reads its own referrer and a restored backup never copies another install's.</li>
 * </ul>
 * Nothing here blocks start-up, shots, rewards or purchases: every call returns at once and failures are logged.
 */
final class CueLabMetrics {
    private static final String TAG = "CueLabMetrics";
    static final int READ_TRIES = 5;
    private static final long[] RETRY_MS = {5_000L, 30_000L};
    private static final String PREFS = "cuelab_metrics";
    private static final String OPT_OUT = "opt_out";

    interface Sink { void emit(String kind, String json); }

    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Sink sink;
    private FirebaseAnalytics analytics;
    private volatile boolean configured;
    private volatile boolean enabled;
    private String buildKind = "none";
    private InstallReferrerClient referrer;
    private int sessionTries;
    private boolean reading;

    CueLabMetrics(Activity activity, Sink sink) {
        this.activity = activity;
        this.sink = sink;
        try {
            ApplicationInfo ai = activity.getPackageManager().getApplicationInfo(activity.getPackageName(), PackageManager.GET_META_DATA);
            Bundle md = ai.metaData;
            String appId = md == null ? null : md.getString("cuelab.firebase.app_id");
            String apiKey = md == null ? null : md.getString("cuelab.firebase.api_key");
            String project = md == null ? null : md.getString("cuelab.firebase.project_id");
            String sender = md == null ? null : md.getString("cuelab.firebase.sender_id");
            buildKind = md == null ? "none" : String.valueOf(md.getString("cuelab.firebase.build_kind", "none"));
            // measurement reads google_app_id from string resources only (written at export with the manifest lines)
            boolean res = activity.getResources().getIdentifier("google_app_id", "string", activity.getPackageName()) != 0;
            if (!res) Log.w(TAG, "No google_app_id resource: Analytics stays off");
            if (res && appId != null && !appId.isEmpty() && apiKey != null && !apiKey.isEmpty() && project != null && !project.isEmpty()) {
                if (FirebaseApp.getApps(activity).isEmpty()) {
                    FirebaseOptions.Builder b = new FirebaseOptions.Builder().setApplicationId(appId).setApiKey(apiKey).setProjectId(project);
                    if (sender != null && !sender.isEmpty()) b.setGcmSenderId(sender);
                    FirebaseApp.initializeApp(activity.getApplicationContext(), b.build());
                }
                analytics = FirebaseAnalytics.getInstance(activity.getApplicationContext());
                analytics.setAnalyticsCollectionEnabled(false);   // until applyConsent
                configured = true;
            }
        } catch (Throwable e) {
            Log.w(TAG, "Analytics not started", e);
            configured = false;
            analytics = null;
        }
    }

    boolean configured() { return configured; }

    /** Firebase Test Lab, a monkey run or an instrumented test harness: never production traffic. */
    boolean testHarness() {
        try {
            if (ActivityManager.isUserAMonkey()) return true;
            if (Build.VERSION.SDK_INT >= 29 && ActivityManager.isRunningInUserTestHarness()) return true;
            return "true".equals(Settings.System.getString(activity.getContentResolver(), "firebase.test.lab"));
        } catch (Throwable e) {
            return false;
        }
    }

    private SharedPreferences prefs() { return activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE); }

    boolean optedOut() { return prefs().getBoolean(OPT_OUT, false); }

    /** After the consent form and on every Settings change. Withdrawal also clears this install's stored analytics data. */
    void applyConsent(boolean consentRequired) {
        if (!configured) return;
        try {
            // the consent form's TCF choice, kept by Google's UMP SDK in the app's default preferences file
            SharedPreferences tcf = activity.getSharedPreferences(activity.getPackageName() + "_preferences", Context.MODE_PRIVATE);
            String purposes = tcf.getString("IABTCF_PurposeConsents", "");
            int gdpr = tcf.getInt("IABTCF_gdprApplies", -1);
            boolean was = enabled;
            enabled = MetricsGate.allowed(configured, testHarness(), optedOut(), consentRequired, purposes, gdpr);
            Map<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus> c = new EnumMap<>(FirebaseAnalytics.ConsentType.class);
            FirebaseAnalytics.ConsentStatus s = enabled ? FirebaseAnalytics.ConsentStatus.GRANTED : FirebaseAnalytics.ConsentStatus.DENIED;
            c.put(FirebaseAnalytics.ConsentType.ANALYTICS_STORAGE, s);
            // ad signals (AdMob impressions and Google Ads conversions tied to this install) need TCF purposes 1 and 7
            FirebaseAnalytics.ConsentStatus ad = enabled && MetricsGate.adSignals(consentRequired, purposes, gdpr)
                    ? FirebaseAnalytics.ConsentStatus.GRANTED : FirebaseAnalytics.ConsentStatus.DENIED;
            c.put(FirebaseAnalytics.ConsentType.AD_STORAGE, ad);
            c.put(FirebaseAnalytics.ConsentType.AD_USER_DATA, ad);
            c.put(FirebaseAnalytics.ConsentType.AD_PERSONALIZATION, FirebaseAnalytics.ConsentStatus.DENIED);
            analytics.setConsent(c);
            analytics.setAnalyticsCollectionEnabled(enabled);
            if (enabled) {
                analytics.setUserProperty(FirebaseAnalytics.UserProperty.ALLOW_AD_PERSONALIZATION_SIGNALS, "false");
                AttributionTag t = storedTag();
                analytics.setUserProperty("build_kind", kindFor(t));
                if (t != null) setTagProperties(t);
            } else if (was) {
                analytics.resetAnalyticsData();   // withdrawn: this install's pending data and app instance id go
            }
        } catch (Throwable e) {
            Log.w(TAG, "Consent not applied", e);
        }
    }

    void setOptOut(boolean out, boolean consentRequired) {
        prefs().edit().putBoolean(OPT_OUT, out).apply();
        applyConsent(consentRequired);
        // switched off: clear this install's data even when collection never ran in this session
        if (out && configured && analytics != null) {
            try { analytics.resetAnalyticsData(); } catch (Throwable e) { Log.w(TAG, "Data not cleared", e); }
        }
    }

    boolean enabled() { return enabled; }

    /** The build kind sent with every event: "qa" for a QA build, or for a Play install from the QA link. */
    private String kindFor(AttributionTag t) {
        if (t != null && AttributionTag.QA_CAMPAIGN.equals(t.campaign)) return "qa";
        return buildKind.matches("[a-z0-9_]{1,36}") ? buildKind : "none";
    }

    /** True when handed to Analytics. */
    boolean logEvent(String name, String json) {
        if (!enabled || analytics == null) return false;
        try {
            JSONObject o = json == null || json.isEmpty() ? new JSONObject() : new JSONObject(json);
            Map<String, Object> m = new HashMap<>();
            for (Iterator<String> it = o.keys(); it.hasNext(); ) {
                String k = it.next();
                Object v = o.get(k);
                if (v instanceof Double || v instanceof Float) {
                    double d = ((Number) v).doubleValue();
                    if (d != Math.rint(d)) { Log.w(TAG, "Dropped " + name + ": fractional " + k); return false; }
                    v = (long) d;
                }
                m.put(k, v);
            }
            if (!MetricsGate.validEvent(name, m)) { Log.w(TAG, "Dropped " + name + ": not allowlisted"); return false; }
            Bundle b = new Bundle();
            for (Map.Entry<String, Object> e : m.entrySet()) {
                if (e.getValue() instanceof String) b.putString(e.getKey(), (String) e.getValue());
                else b.putLong(e.getKey(), ((Number) e.getValue()).longValue());
            }
            analytics.logEvent(name, b);
            return true;
        } catch (Throwable e) {
            Log.w(TAG, "Event not logged", e);
            return false;
        }
    }

    // ------------------------------------------------------------------ install referrer

    private File tagFile() { return new File(activity.getNoBackupFilesDir(), "cuelab_referrer.json"); }

    private JSONObject readState() {
        try {
            File f = tagFile();
            if (!f.exists()) return new JSONObject();
            byte[] buf = new byte[(int) Math.min(f.length(), 4096)];
            try (FileInputStream in = new FileInputStream(f)) {
                int n = in.read(buf);
                return new JSONObject(new String(buf, 0, Math.max(0, n), StandardCharsets.UTF_8));
            }
        } catch (Throwable e) {
            return new JSONObject();
        }
    }

    private void writeState(JSONObject o) {
        try (FileOutputStream out = new FileOutputStream(tagFile())) {
            out.write(o.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Throwable e) {
            Log.w(TAG, "Referrer state not saved", e);
        }
    }

    AttributionTag storedTag() {
        JSONObject s = readState();
        return s.optBoolean("done", false) ? tagFrom(s) : null;
    }

    private static AttributionTag tagFrom(JSONObject s) {
        return AttributionTag.restore(s.optString("source", "none"), s.optString("medium", "none"), s.optString("campaign", "none"));
    }

    private void setTagProperties(AttributionTag t) {
        if (analytics == null || !enabled) return;
        analytics.setUserProperty("acq_source", t.source);
        analytics.setUserProperty("acq_medium", t.medium);
        analytics.setUserProperty("acq_campaign", t.campaign);
        analytics.setUserProperty("build_kind", kindFor(t));
    }

    /** The app store that installed this app, or null (adb, a file manager) / "" when unknown. */
    @SuppressWarnings("deprecation")   // getInstallerPackageName: only below Android 11
    private String installer() {
        try {
            PackageManager pm = activity.getPackageManager();
            String pkg = activity.getPackageName();
            if (Build.VERSION.SDK_INT >= 30) return pm.getInstallSourceInfo(pkg).getInstallingPackageName();
            return pm.getInstallerPackageName(pkg);
        } catch (Throwable e) {
            return "";
        }
    }

    /** Once per installation; the result (or its stored copy) goes to the game as a "referrer" event. */
    void readReferrerOnce() {
        JSONObject s = readState();
        if (s.optBoolean("done", false)) {
            AttributionTag t = tagFrom(s);
            emitTag(t, s.optString("how", "stored"));
            return;
        }
        if (reading) return;
        int tries = s.optInt("tries", 0);
        if (tries >= READ_TRIES) {
            finish(AttributionTag.NONE, "gave_up");
            return;
        }
        String from = installer();
        if (!"".equals(from) && !AttributionTag.PLAY_STORE.equals(from)) {
            finish(AttributionTag.NONE, "not_play");   // adb, a file manager or another store: no Play attribution
            return;
        }
        reading = true;
        try {
            s.put("tries", tries + 1);
            writeState(s);
            referrer = InstallReferrerClient.newBuilder(activity.getApplicationContext()).build();
            referrer.startConnection(new InstallReferrerStateListener() {
                @Override public void onInstallReferrerSetupFinished(int code) {
                    switch (code) {
                        case InstallReferrerClient.InstallReferrerResponse.OK:
                            String raw = null;
                            try {
                                ReferrerDetails d = referrer.getInstallReferrer();
                                raw = d.getInstallReferrer();
                            } catch (Throwable e) {
                                Log.w(TAG, "Referrer read failed", e);
                                end();
                                retryLater();
                                return;
                            }
                            end();
                            finish(AttributionTag.parse(raw), raw == null || raw.isEmpty() ? "empty" : "play");
                            break;
                        case InstallReferrerClient.InstallReferrerResponse.FEATURE_NOT_SUPPORTED:
                        case InstallReferrerClient.InstallReferrerResponse.DEVELOPER_ERROR:
                        case InstallReferrerClient.InstallReferrerResponse.PERMISSION_ERROR:
                            end();
                            finish(AttributionTag.NONE, "unavailable");   // no Play Store, a sideload or an old Play app
                            break;
                        default:   // SERVICE_UNAVAILABLE, SERVICE_DISCONNECTED: transient
                            end();
                            retryLater();
                    }
                }
                @Override public void onInstallReferrerServiceDisconnected() {
                    end();
                    retryLater();
                }
            });
        } catch (Throwable e) {
            Log.w(TAG, "Referrer client not started", e);
            end();
            retryLater();
        }
    }

    private void end() {
        reading = false;
        try { if (referrer != null) referrer.endConnection(); } catch (Throwable ignored) {}
        referrer = null;
    }

    private void retryLater() {
        if (sessionTries >= RETRY_MS.length) return;   // the next launch tries again, up to READ_TRIES in all
        long wait = RETRY_MS[sessionTries++];
        main.postDelayed(this::readReferrerOnce, wait);
    }

    private void finish(AttributionTag t, String how) {
        JSONObject s = readState();
        if (s.optBoolean("done", false)) { emitTag(tagFrom(s), s.optString("how", "stored")); return; }   // never overwritten
        try {
            s.put("done", true);
            s.put("source", t.source);
            s.put("medium", t.medium);
            s.put("campaign", t.campaign);
            s.put("how", how);
            writeState(s);
        } catch (Throwable ignored) {}
        setTagProperties(t);
        emitTag(t, how);
    }

    private void emitTag(AttributionTag t, String how) {
        try {
            JSONObject o = new JSONObject();
            o.put("source", t.source);
            o.put("medium", t.medium);
            o.put("campaign", t.campaign);
            o.put("how", how);
            sink.emit("referrer", o.toString());
        } catch (Throwable ignored) {}
    }

    JSONObject status(boolean consentRequired) {
        JSONObject o = new JSONObject();
        try {
            o.put("configured", configured);
            o.put("enabled", enabled);
            o.put("opted_out", optedOut());
            o.put("consent_required", consentRequired);
            o.put("test_harness", testHarness());
            o.put("build_kind", buildKind);
        } catch (Throwable ignored) {}
        return o;
    }
}
