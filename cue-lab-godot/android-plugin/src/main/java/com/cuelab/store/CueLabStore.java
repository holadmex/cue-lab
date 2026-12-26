package com.cuelab.store;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;

import androidx.annotation.NonNull;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;
import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.interstitial.InterstitialAd;
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;
import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Google Play Billing (one-time products) and AdMob (interstitial + rewarded, behind Google's consent form) for the
 * Godot game. A port of cue-lab-prod's Store.java: the same products, acknowledgement, restore and ad rules. Results go
 * back to GDScript (core/shop.gd) as one signal, store_event(kind, json), with kind one of products, owned, purchase,
 * restore, ad_finished, refresh — the WebView app's window.cueLab* callbacks. Only the listed product IDs can ever be
 * queried or bought.
 */
public class CueLabStore extends GodotPlugin implements PurchasesUpdatedListener {
    static final Set<String> PRODUCTS = Collections.unmodifiableSet(new HashSet<>(Arrays.asList(
            "remove_ads", "ai_coach", "bank_guide", "tcp", "training_pack", "cue_carbon", "cue_diamond", "cue_lab_pro", "cue_lab_pro_launch")));
    private static final String TAG = "CueLabStore";
    private static final SignalInfo EVENT = new SignalInfo("store_event", String.class, String.class);

    private final Handler main = new Handler(Looper.getMainLooper());
    private BillingClient billing;
    private final Map<String, ProductDetails> details = new HashMap<>();
    private volatile boolean billingReady;
    private volatile boolean destroyed;
    private final AtomicBoolean started = new AtomicBoolean(false);

    private String interstitialId = "", rewardedId = "";
    private ConsentInformation consent;
    private final AtomicBoolean adsStarted = new AtomicBoolean(false);
    private final AtomicBoolean adsReady = new AtomicBoolean(false);
    private volatile InterstitialAd interstitial;
    private volatile RewardedAd rewarded;
    private final AdSlot adSlot = new AdSlot();   // the one ad opening or up, and the number of the last one started
    private final Set<String> acknowledging = Collections.synchronizedSet(new HashSet<>());
    private final List<String[]> pendingEvents = Collections.synchronizedList(new ArrayList<>());
    private static final int MAX_PENDING_EVENTS = 16;
    private volatile boolean pendingInterstitialPreload, pendingRewardedPreload;
    private int interstitialRetry, rewardedRetry;
    private static final int MAX_AUTO_RETRIES = 2;
    // true only while a retry is queued on the handler (the retry count alone cannot tell "waiting" from "used up")
    private boolean interstitialRetryWaiting, rewardedRetryWaiting;
    private final Runnable retryInterstitialTask = () -> { interstitialRetryWaiting = false; loadInterstitial(); };
    private final Runnable retryRewardedTask = () -> { rewardedRetryWaiting = false; loadRewarded(); };
    /** A preloaded ad is replaced once AdAge calls it stale (AdMob may not count an ad shown after about an hour):
     *  checked every STALE_CHECK_MS while the app is in front, on resume, and before it is shown. */
    private static final long STALE_CHECK_MS = 5L * 60 * 1000;
    private volatile long interstitialAt, rewardedAt;           // SystemClock.elapsedRealtime() when loaded
    private boolean interstitialLoading, rewardedLoading;      // main thread only: one load at a time per kind
    private volatile boolean paused;
    private final Runnable staleCheck = new Runnable() {
        @Override public void run() {
            refreshStale();
            if (!paused && !destroyed) main.postDelayed(this, STALE_CHECK_MS);
        }
    };

    public CueLabStore(Godot godot) { super(godot); }

    @NonNull @Override public String getPluginName() { return "CueLabStore"; }

    @NonNull @Override public Set<SignalInfo> getPluginSignals() { return Collections.singleton(EVENT); }

    /** Called once by the game: the ad unit IDs (Google's test IDs in test builds), then billing and consent start. */
    @UsedByGodot
    public void start(String interstitialUnit, String rewardedUnit) {
        if (!started.compareAndSet(false, true)) return;
        interstitialId = interstitialUnit == null ? "" : interstitialUnit;
        rewardedId = rewardedUnit == null ? "" : rewardedUnit;
        main.post(() -> {
            Activity activity = getActivity();
            if (activity == null || destroyed) return;
            billing = BillingClient.newBuilder(activity)
                    .setListener(this)
                    .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                    .build();
            connectBilling();
            startConsentAndAds(activity);
        });
    }

    /** When the app was first installed (ms), so the launch week can't restart by clearing data. */
    @UsedByGodot
    public long firstInstallTime() {
        try {
            Activity a = getActivity();
            return a == null ? 0 : a.getPackageManager().getPackageInfo(a.getPackageName(), 0).firstInstallTime;
        } catch (Exception e) { return 0; }
    }

    // ---------------- Billing ----------------

    private void connectBilling() {
        if (destroyed || billing == null) return;
        billing.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(@NonNull BillingResult result) {
                billingReady = result.getResponseCode() == BillingClient.BillingResponseCode.OK;
                Log.i(TAG, "Billing setup: " + result.getResponseCode());
                if (billingReady) { queryProducts(); restore(""); }
            }
            @Override public void onBillingServiceDisconnected() {
                billingReady = false;
                main.postDelayed(() -> connectBilling(), 5000);
            }
        });
    }

    @UsedByGodot
    public boolean billingReady() { return billingReady; }

    private static ProductDetails.OneTimePurchaseOfferDetails firstOffer(ProductDetails d) {
        if (d == null) return null;
        List<ProductDetails.OneTimePurchaseOfferDetails> list = d.getOneTimePurchaseOfferDetailsList();
        if (list != null && !list.isEmpty()) return list.get(0);
        return d.getOneTimePurchaseOfferDetails();
    }

    private void queryProducts() {
        if (!billingReady) return;
        List<QueryProductDetailsParams.Product> list = new ArrayList<>();
        for (String id : PRODUCTS) list.add(QueryProductDetailsParams.Product.newBuilder().setProductId(id).setProductType(BillingClient.ProductType.INAPP).build());
        billing.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(list).build(), (result, found) -> {
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK || found == null) { Log.w(TAG, "Product query: " + result.getResponseCode()); return; }
            JSONObject prices = new JSONObject();
            try {
                synchronized (details) {
                    for (ProductDetails d : found.getProductDetailsList()) {
                        if (!PRODUCTS.contains(d.getProductId())) continue;
                        details.put(d.getProductId(), d);
                        ProductDetails.OneTimePurchaseOfferDetails offer = firstOffer(d);
                        if (offer != null) prices.put(d.getProductId(), new JSONObject().put("price", offer.getFormattedPrice()));
                    }
                }
            } catch (Exception error) { Log.w(TAG, "Prices", error); }
            Log.i(TAG, "Products found: " + prices.length());
            send("products", prices.toString());
        });
    }

    /** Opens Google Play's purchase sheet for one product. */
    @UsedByGodot
    public void buy(String id) {
        if (!PRODUCTS.contains(id)) return;
        main.post(() -> {
            ProductDetails d;
            synchronized (details) { d = details.get(id); }
            Activity activity = getActivity();
            if (!billingReady || d == null || activity == null) {
                purchaseResult(id, "error", billingReady ? "This item is not available yet" : "Google Play is not available");
                if (billingReady) queryProducts();
                return;
            }
            List<BillingFlowParams.ProductDetailsParams> items = new ArrayList<>();
            BillingFlowParams.ProductDetailsParams.Builder item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d);
            ProductDetails.OneTimePurchaseOfferDetails offer = firstOffer(d);
            if (offer != null && offer.getOfferToken() != null && !offer.getOfferToken().isEmpty()) item.setOfferToken(offer.getOfferToken());
            items.add(item.build());
            BillingResult r = billing.launchBillingFlow(activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(items).build());
            if (r.getResponseCode() == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) { purchaseResult(id, "owned", ""); restore(""); }
            else if (r.getResponseCode() != BillingClient.BillingResponseCode.OK) purchaseResult(id, "error", "Google Play error " + r.getResponseCode());
        });
    }

    @Override public void onPurchasesUpdated(@NonNull BillingResult result, List<Purchase> purchases) {
        int code = result.getResponseCode();
        if (code == BillingClient.BillingResponseCode.OK && purchases != null) {
            for (Purchase p : purchases) handle(p);
        } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
            purchaseResult("", "cancel", "");
        } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            purchaseResult("", "owned", "");
            restore("");
        } else {
            purchaseResult("", "error", "Google Play error " + code);
            // An error can arrive after Google Play took the payment: check owned purchases now so it unlocks at once.
            restore("");
        }
    }

    /** A purchase unlocks only once PURCHASED, and is acknowledged so Google does not refund it. */
    private void handle(Purchase p) {
        for (String id : p.getProducts()) {
            if (!PRODUCTS.contains(id)) continue;
            if (p.getPurchaseState() == Purchase.PurchaseState.PURCHASED) {
                if (!p.isAcknowledged()) acknowledge(p, 0);
                purchaseResult(id, "ok", "");
            } else if (p.getPurchaseState() == Purchase.PurchaseState.PENDING) {
                purchaseResult(id, "pending", "");
            }
        }
    }

    private void acknowledge(Purchase p, int attempt) {
        if (destroyed) return;
        final String token = p.getPurchaseToken();
        if (attempt == 0 && !acknowledging.add(token)) return;
        billing.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build(), r -> {
            int code = r.getResponseCode();
            Log.i(TAG, "Acknowledge (try " + (attempt + 1) + "): " + code);
            if (code == BillingClient.BillingResponseCode.OK) acknowledging.remove(token);
            else if (!destroyed && attempt < 5) main.postDelayed(() -> acknowledge(p, attempt + 1), 2000L << attempt);
            else acknowledging.remove(token);
        });
    }

    /** requestId "" = the startup sync (kind owned); otherwise an explicit Restore purchases (kind restore). */
    @UsedByGodot
    public void restore(String requestId) {
        final boolean explicit = requestId != null && !requestId.isEmpty();
        if (!billingReady) { if (explicit) restoreResult(requestId, "error", null); return; }
        billing.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build(), (result, purchases) -> {
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK || purchases == null) {
                Log.w(TAG, "Restore: " + result.getResponseCode());
                if (explicit) restoreResult(requestId, "error", null);
                return;
            }
            JSONArray owned = new JSONArray();
            Set<String> seen = new HashSet<>();
            for (Purchase p : purchases) {
                if (p.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                if (!p.isAcknowledged()) acknowledge(p, 0);
                for (String id : p.getProducts()) if (PRODUCTS.contains(id) && seen.add(id)) owned.put(id);
            }
            if (explicit) restoreResult(requestId, "ok", owned);
            else send("owned", owned.toString());
        });
    }

    private void restoreResult(String requestId, String state, JSONArray owned) {
        try {
            JSONObject v = new JSONObject().put("requestId", requestId).put("state", state);
            if (owned != null) v.put("owned", owned);
            send("restore", v.toString());
        } catch (Exception error) { Log.w(TAG, "Restore response", error); }
    }

    private void purchaseResult(String id, String state, String message) {
        try { send("purchase", new JSONObject().put("id", id).put("state", state).put("message", message).toString()); }
        catch (Exception ignored) { }
    }

    // ---------------- Ads ----------------

    /** Google's consent form (EEA/UK) first; ads are only requested once consent allows it. */
    private void startConsentAndAds(Activity activity) {
        consent = UserMessagingPlatform.getConsentInformation(activity);
        consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(),
                () -> UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, formError -> {
                    if (formError != null) Log.w(TAG, "Consent form: " + formError.getMessage());
                    if (consent.canRequestAds()) startAds();
                    applyMetricsConsent();
                    send("refresh", "{}");
                }),
                error -> {
                    Log.w(TAG, "Consent update: " + error.getMessage());
                    applyMetricsConsent();   // offline: a choice made before still applies; unknown keeps collection off
                });
        if (consent.canRequestAds()) startAds();
        applyMetricsConsent();
    }

    // ---------------- Usage statistics (CueLabMetrics: Firebase Analytics + Play Install Referrer) ----------------

    private CueLabMetrics metrics;

    /** Created on first use; without a Firebase configuration in this build it stays a no-op. */
    private synchronized CueLabMetrics metrics() {
        if (metrics == null) {
            Activity a = getActivity();
            if (a == null) return null;
            metrics = new CueLabMetrics(a, this::send);
        }
        return metrics;
    }

    /** Consent known (the form answered or not needed): collection follows it. Unknown: stays off. */
    private void applyMetricsConsent() {
        CueLabMetrics m = metrics();
        if (m == null || consent == null) return;
        ConsentInformation.PrivacyOptionsRequirementStatus st = consent.getPrivacyOptionsRequirementStatus();
        if (st == ConsentInformation.PrivacyOptionsRequirementStatus.UNKNOWN) return;
        m.applyConsent(st == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED);
        send("metrics_status", "{}");
    }

    private boolean metricsConsentRequired() {
        return consent == null || consent.getPrivacyOptionsRequirementStatus() != ConsentInformation.PrivacyOptionsRequirementStatus.NOT_REQUIRED;
    }

    /** The game's Metrics: starts the once-per-install referrer read (asynchronous; the result is a "referrer" event). */
    @UsedByGodot
    public void metricsStart() {
        main.post(() -> {
            CueLabMetrics m = metrics();
            if (m != null) m.readReferrerOnce();
        });
    }

    @UsedByGodot
    public String metricsStatus() {
        CueLabMetrics m = metrics();
        return m == null ? "{}" : m.status(metricsConsentRequired()).toString();
    }

    /** True only when the event was really handed to Analytics (collection on and allowlisted). */
    @UsedByGodot
    public boolean metricsEvent(String name, String json) {
        CueLabMetrics m = metrics();
        return m != null && m.logEvent(name, json);
    }

    /** Settings > Share usage statistics (true: switched off). */
    @UsedByGodot
    public void metricsOptOut(boolean out) {
        main.post(() -> {
            CueLabMetrics m = metrics();
            if (m == null) return;
            m.setOptOut(out, metricsConsentRequired());
            if (consent == null || consent.getPrivacyOptionsRequirementStatus() == ConsentInformation.PrivacyOptionsRequirementStatus.UNKNOWN) {
                if (out) m.applyConsent(true);   // switched off before consent is known: certainly off
            }
            send("metrics_status", "{}");
        });
    }

    private void startAds() {
        Activity activity = getActivity();
        if (destroyed || activity == null || !adsStarted.compareAndSet(false, true)) return;
        // Just-in-time preloading: do NOT eagerly request both Interstitial and Rewarded on cold launch
        // (avoids wasting matched requests on players in their first 10 free matches or quick exits).
        new Thread(() -> MobileAds.initialize(activity, status -> main.post(() -> {
            if (destroyed) return;
            adsReady.set(true);
            main.removeCallbacks(staleCheck);
            if (!paused) {
                main.postDelayed(staleCheck, STALE_CHECK_MS);
                if (pendingInterstitialPreload) {
                    pendingInterstitialPreload = false;
                    if (interstitial == null && !interstitialLoading) {
                        interstitialRetry = 0;
                        main.removeCallbacks(retryInterstitialTask);
                        loadInterstitial();
                    }
                }
                if (pendingRewardedPreload) {
                    pendingRewardedPreload = false;
                    if (rewarded == null && !rewardedLoading) {
                        rewardedRetry = 0;
                        main.removeCallbacks(retryRewardedTask);
                        loadRewarded();
                    }
                }
            }
        }))).start();
    }

    /** Contextually preload an ad only when the player is on a screen/match that can actually use it. */
    @UsedByGodot
    public void preloadAd(String kind) {
        if (destroyed) return;
        final boolean isRewarded = "rewarded".equals(kind);
        if (!isRewarded && !"interstitial".equals(kind)) return;
        main.post(() -> {
            if (destroyed) return;
            if (!adsReady.get() || paused) {
                if (isRewarded) pendingRewardedPreload = true;
                else pendingInterstitialPreload = true;
                return;
            }
            if (isRewarded) {
                if (rewarded != null && stale(true)) { rewarded = null; }
                if (rewarded == null && !rewardedLoading) {
                    rewardedRetry = 0;
                    main.removeCallbacks(retryRewardedTask);
                    loadRewarded();
                }
            } else {
                if (interstitial != null && stale(false)) { interstitial = null; }
                if (interstitial == null && !interstitialLoading) {
                    interstitialRetry = 0;
                    main.removeCallbacks(retryInterstitialTask);
                    loadInterstitial();
                }
            }
        });
    }

    @UsedByGodot
    public boolean privacyOptionsRequired() {
        return consent != null && consent.getPrivacyOptionsRequirementStatus() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
    }

    @UsedByGodot
    public void showPrivacyOptions() {
        main.post(() -> {
            Activity activity = getActivity();
            if (activity == null || consent == null) return;
            UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> {
                if (error != null) Log.w(TAG, "Privacy options: " + error.getMessage());
                if (consent.canRequestAds()) startAds();
                applyMetricsConsent();   // a choice changed or withdrawn there applies to usage statistics too
            });
        });
    }

    private void scheduleInterstitialRetry() {
        main.removeCallbacks(retryInterstitialTask);
        if (destroyed || interstitialRetry >= MAX_AUTO_RETRIES) return;
        if (paused) { pendingInterstitialPreload = true; return; }   // the failure arrived in the background: reload on resume
        long delay = interstitialRetry == 0 ? 30_000L : 120_000L;
        interstitialRetry++;
        interstitialRetryWaiting = true;
        main.postDelayed(retryInterstitialTask, delay);
    }

    private void scheduleRewardedRetry() {
        main.removeCallbacks(retryRewardedTask);
        if (destroyed || rewardedRetry >= MAX_AUTO_RETRIES) return;
        if (paused) { pendingRewardedPreload = true; return; }   // the failure arrived in the background: reload on resume
        long delay = rewardedRetry == 0 ? 30_000L : 120_000L;
        rewardedRetry++;
        rewardedRetryWaiting = true;
        main.postDelayed(retryRewardedTask, delay);
    }

    private void loadInterstitial() {
        Activity activity = getActivity();
        if (destroyed || paused || !adsReady.get() || activity == null || interstitialId.isEmpty() || interstitialLoading) return;
        main.removeCallbacks(retryInterstitialTask);
        interstitialRetryWaiting = false;
        interstitialLoading = true;
        loadEvent("interstitial", "request", -1);
        try {
        InterstitialAd.load(activity, interstitialId, new AdRequest.Builder().build(), new InterstitialAdLoadCallback() {
            @Override public void onAdLoaded(@NonNull InterstitialAd ad) { interstitialLoading = false; interstitialAt = SystemClock.elapsedRealtime(); interstitial = ad; interstitialRetry = 0; main.removeCallbacks(retryInterstitialTask); Log.i(TAG, "Interstitial ready"); loadEvent("interstitial", "loaded", -1); }
            @Override public void onAdFailedToLoad(@NonNull LoadAdError error) {
                interstitialLoading = false;
                interstitial = null; Log.w(TAG, "Interstitial load: " + error.getCode());
                loadEvent("interstitial", error.getCode() == AdRequest.ERROR_CODE_NO_FILL ? "nofill" : "error", error.getCode());
                scheduleInterstitialRetry();
            }
        });
        } catch (RuntimeException error) {   // never leave the flag set with no load running (second review R19-F5)
            interstitialLoading = false;
            Log.w(TAG, "Interstitial load call", error);
            scheduleInterstitialRetry();
        }
    }

    private void loadRewarded() {
        Activity activity = getActivity();
        if (destroyed || paused || !adsReady.get() || activity == null || rewardedId.isEmpty() || rewardedLoading) return;
        main.removeCallbacks(retryRewardedTask);
        rewardedRetryWaiting = false;
        rewardedLoading = true;
        loadEvent("rewarded", "request", -1);
        try {
        RewardedAd.load(activity, rewardedId, new AdRequest.Builder().build(), new RewardedAdLoadCallback() {
            @Override public void onAdLoaded(@NonNull RewardedAd ad) { rewardedLoading = false; rewardedAt = SystemClock.elapsedRealtime(); rewarded = ad; rewardedRetry = 0; main.removeCallbacks(retryRewardedTask); Log.i(TAG, "Rewarded ready"); loadEvent("rewarded", "loaded", -1); }
            @Override public void onAdFailedToLoad(@NonNull LoadAdError error) {
                rewardedLoading = false;
                rewarded = null; Log.w(TAG, "Rewarded load: " + error.getCode());
                loadEvent("rewarded", error.getCode() == AdRequest.ERROR_CODE_NO_FILL ? "nofill" : "error", error.getCode());
                scheduleRewardedRetry();
            }
        });
        } catch (RuntimeException error) {   // never leave the flag set with no load running (second review R19-F5)
            rewardedLoading = false;
            Log.w(TAG, "Rewarded load call", error);
            scheduleRewardedRetry();
        }
    }

    @UsedByGodot
    public boolean adReady(String kind) {
        if (stale("rewarded".equals(kind))) {
            main.post(this::refreshStale);   // replaced now; ready again in a few seconds
            return false;
        }
        return "rewarded".equals(kind) ? rewarded != null : "interstitial".equals(kind) && interstitial != null;
    }

    /** A loaded ad past AdAge.MAX_AGE_MS. */
    private boolean stale(boolean isRewarded) {
        return AdAge.stale(isRewarded ? rewarded != null : interstitial != null, isRewarded ? rewardedAt : interstitialAt, SystemClock.elapsedRealtime());
    }

    /** Main thread: silently drops expired unused ads without re-requesting in the background. */
    private void refreshStale() {
        if (destroyed || !adsStarted.get() || adSlot.busy()) return;
        if (stale(false)) { Log.i(TAG, "Interstitial stale, cleared until next eligible match"); interstitial = null; }
        if (stale(true)) { Log.i(TAG, "Rewarded stale, cleared until next rewarded screen"); rewarded = null; }
    }

    /** Shows a loaded ad. False straight away when none is ready; otherwise the game hears back through ad_finished. */
    @UsedByGodot
    public boolean showAd(String kind) {
        if (destroyed) return false;
        final boolean isRewarded = "rewarded".equals(kind);
        if (!isRewarded && !"interstitial".equals(kind)) return false;
        if (isRewarded ? rewarded == null : interstitial == null) {
            main.post(() -> {
                if (destroyed) return;
                if (!adsReady.get() || paused) {
                    if (isRewarded) pendingRewardedPreload = true;
                    else pendingInterstitialPreload = true;
                    return;
                }
                if (isRewarded) {
                    if (rewarded == null && !rewardedLoading) {
                        rewardedRetry = 0;
                        main.removeCallbacks(retryRewardedTask);
                        loadRewarded();
                    }
                } else {
                    if (interstitial == null && !interstitialLoading) {
                        interstitialRetry = 0;
                        main.removeCallbacks(retryInterstitialTask);
                        loadInterstitial();
                    }
                }
            });
            return false;
        }
        if (stale(isRewarded)) { main.post(this::refreshStale); return false; }   // would not count: replaced instead
        // numbered before showAd returns, so the game's adSeq() names this attempt (fix brief 24 Dec §1)
        final AdAttempt at = adSlot.start(kind);
        if (at == null) return false;
        main.post(() -> {
            Activity activity = getActivity();
            FullScreenContentCallback done = new FullScreenContentCallback() {
                @Override public void onAdShowedFullScreenContent() { String j = at.shown(); if (j != null) send("ad_shown", j); }
                @Override public void onAdDismissedFullScreenContent() { finishAd(at, false); }
                @Override public void onAdFailedToShowFullScreenContent(@NonNull AdError error) { Log.w(TAG, "Show: " + error.getCode()); finishAd(at, true); }
            };
            try {
                if (activity == null) { finishAd(at, true); return; }
                if (isRewarded) {
                    RewardedAd ad = rewarded; rewarded = null;
                    if (ad == null) { finishAd(at, true); return; }
                    ad.setFullScreenContentCallback(done);
                    // the reward is told when it is earned, apart from the close, so a lost close cannot lose it
                    ad.show(activity, reward -> { String j = at.earned(); if (j != null) send("ad_earned", j); });
                } else {
                    InterstitialAd ad = interstitial; interstitial = null;
                    if (ad == null) { finishAd(at, true); return; }
                    ad.setFullScreenContentCallback(done);
                    ad.show(activity);
                }
            } catch (Exception error) {
                Log.w(TAG, "Ad show exception", error);
                finishAd(at, true);
            }
        });
        return true;
    }

    /** The number of the last ad showAd started (the game keeps it with its request). */
    @UsedByGodot
    public int adSeq() {
        return adSlot.lastSeq();
    }

    /** True while an ad of ours is opening or on screen. */
    @UsedByGodot
    public boolean adBusy() {
        return adSlot.busy();
    }

    /** The game settled ad seq as lost: the SDK never reported it closed although the game has had the screen back
     *  (recheck 26 Dec §1). Frees the slot only while that attempt holds it, so a newer ad is never freed; the old
     *  attempt's later reports still reach the game (a late reward is paid once there, a late close is ignored). */
    @UsedByGodot
    public void adRelease(int seq) {
        if (adSlot.release(seq)) Log.i(TAG, "ad " + seq + " released by the game (no close report)");
    }

    /** The one end of an attempt (a second report of it is dropped). A rewarded ad is replaced straight away, as
     *  before and as on the iPhone (the next tap may come soon); interstitials preload contextually. */
    private void finishAd(AdAttempt at, boolean failed) {
        String j = at.finish(failed);
        if (j == null) return;
        adSlot.end(at);   // frees the slot only while this attempt still holds it (not after the game released it)
        Log.i(TAG, at.kind + " ad " + at.seq + " finished: " + j);
        send("ad_finished", j);
        if ("rewarded".equals(at.kind)) {
            main.post(() -> {
                if (destroyed) return;
                rewardedRetry = 0;
                main.removeCallbacks(retryRewardedTask);
                if (paused || !adsReady.get()) pendingRewardedPreload = true;
                else if (rewarded == null && !rewardedLoading) loadRewarded();
            });
        }
    }

    /** A local count of real SDK loads, apart from the game's preload calls (no identifiers). */
    private void loadEvent(String kind, String result, int code) {
        if (paused) return;   // never queued: the queue keeps the events that matter (purchases, ad results)
        send("ad_load", "{\"kind\":\"" + kind + "\",\"result\":\"" + result + "\",\"code\":" + code + "}");
    }

    // ---------------- Shared ----------------

    /** To GDScript on Godot's own thread, guarded against paused/finishing GLThread (fixes Android 16 SIGSEGV). */
    private void enqueueEvent(String kind, String json) {
        synchronized (pendingEvents) {
            if (pendingEvents.size() >= MAX_PENDING_EVENTS) pendingEvents.remove(0);
            pendingEvents.add(new String[]{kind, json});
        }
    }

    private void send(String kind, String json) {
        if (destroyed) return;
        Activity activity = getActivity();
        if (paused || activity == null || activity.isFinishing() || activity.isDestroyed()) {
            enqueueEvent(kind, json);
            return;
        }
        try {
            runOnRenderThread(() -> {
                if (destroyed) return;
                Activity act = getActivity();
                if (paused || act == null || act.isFinishing() || act.isDestroyed()) {
                    enqueueEvent(kind, json);
                    return;
                }
                try {
                    emitSignal(EVENT.getName(), kind, json);
                } catch (Throwable error) {
                    Log.w(TAG, "emitSignal failed safely", error);
                }
            });
        } catch (Throwable error) {
            Log.w(TAG, "runOnRenderThread deferred", error);
            if (!destroyed) enqueueEvent(kind, json);
        }
    }

    private void flushPendingEvents() {
        List<String[]> copy;
        synchronized (pendingEvents) {
            if (pendingEvents.isEmpty()) return;
            copy = new ArrayList<>(pendingEvents);
            pendingEvents.clear();
        }
        for (String[] ev : copy) {
            send(ev[0], ev[1]);
        }
    }

    @Override public void onMainPause() {
        paused = true;
        main.removeCallbacks(staleCheck);
        main.removeCallbacks(retryInterstitialTask);
        main.removeCallbacks(retryRewardedTask);
        // a retry that was waiting is dropped with the callbacks above: reload on resume instead
        if (interstitialRetryWaiting && interstitial == null && !interstitialLoading) pendingInterstitialPreload = true;
        if (rewardedRetryWaiting && rewarded == null && !rewardedLoading) pendingRewardedPreload = true;
        interstitialRetryWaiting = false;
        rewardedRetryWaiting = false;
        super.onMainPause();
    }

    @Override public void onMainResume() {
        super.onMainResume();
        paused = false;
        flushPendingEvents();
        if (adsStarted.get()) {
            main.removeCallbacks(staleCheck);
            main.post(staleCheck);
        }
        main.post(() -> {
            if (destroyed || paused || !adsReady.get()) return;
            if (pendingInterstitialPreload) {
                pendingInterstitialPreload = false;
                if (interstitial == null && !interstitialLoading) {
                    interstitialRetry = 0;
                    main.removeCallbacks(retryInterstitialTask);
                    loadInterstitial();
                }
            }
            if (pendingRewardedPreload) {
                pendingRewardedPreload = false;
                if (rewarded == null && !rewardedLoading) {
                    rewardedRetry = 0;
                    main.removeCallbacks(retryRewardedTask);
                    loadRewarded();
                }
            }
        });
    }

    @Override public void onMainDestroy() {
        destroyed = true;
        main.removeCallbacksAndMessages(null);
        if (billing != null && billing.isReady()) billing.endConnection();
        super.onMainDestroy();
    }
}
