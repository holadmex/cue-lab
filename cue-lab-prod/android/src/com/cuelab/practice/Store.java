package com.cuelab.practice;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.webkit.WebView;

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
import com.google.android.gms.ads.RequestConfiguration;
import com.google.android.gms.ads.interstitial.InterstitialAd;
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Google Play Billing (one-time products) and AdMob (interstitial + rewarded,
 * behind Google's consent form) for the game page. The page talks to this
 * through MainActivity's CueLabNative bridge and gets answers back through
 * window.cueLabProducts / cueLabOwned / cueLabPurchase / cueLabAdFinished.
 * Only the product IDs listed here can ever be queried or bought.
 */
final class Store implements PurchasesUpdatedListener {
    static final Set<String> PRODUCTS = Collections.unmodifiableSet(new HashSet<>(java.util.Arrays.asList(
            "remove_ads", "bank_guide", "tcp", "training_pack", "cue_carbon", "cue_diamond", "cue_lab_pro", "cue_lab_pro_launch")));
    private static final String TAG = "CueLabStore";

    private final Activity activity;
    private final WebView page;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final BillingClient billing;
    private final Map<String, ProductDetails> details = new HashMap<>();
    private volatile boolean billingReady;
    private volatile boolean destroyed;

    private ConsentInformation consent;
    private final AtomicBoolean adsStarted = new AtomicBoolean(false);
    private volatile InterstitialAd interstitial;
    private volatile RewardedAd rewarded;
    private final AtomicBoolean adShowing = new AtomicBoolean(false);
    private final Set<String> acknowledging = Collections.synchronizedSet(new HashSet<>());
    private int interstitialRetry, rewardedRetry;

    Store(Activity activity, WebView page) {
        this.activity = activity;
        this.page = page;
        billing = BillingClient.newBuilder(activity)
                .setListener(this)
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .build();
        connectBilling();
        startConsentAndAds();
    }

    // ---------------- Billing ----------------

    private void connectBilling() {
        if (destroyed) return;
        billing.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(BillingResult result) {
                billingReady = result.getResponseCode() == BillingClient.BillingResponseCode.OK;
                Log.i(TAG, "Billing setup: " + result.getResponseCode());
                if (billingReady) { queryProducts(); restore(); }
            }
            @Override public void onBillingServiceDisconnected() {
                billingReady = false;
                main.postDelayed(() -> connectBilling(), 5000);
            }
        });
    }

    boolean billingReady() { return billingReady; }

    private static ProductDetails.OneTimePurchaseOfferDetails firstOffer(ProductDetails d) {
        if (d == null) return null;
        List<ProductDetails.OneTimePurchaseOfferDetails> list = d.getOneTimePurchaseOfferDetailsList();
        if (list != null && !list.isEmpty()) return list.get(0);
        return d.getOneTimePurchaseOfferDetails();
    }

    void queryProducts() {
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
            call("cueLabProducts", prices.toString());
        });
    }

    /** Starts Google Play's purchase sheet for one product. */
    void buy(String id) {
        if (!PRODUCTS.contains(id)) return;
        main.post(() -> {
            ProductDetails d;
            synchronized (details) { d = details.get(id); }
            if (!billingReady || d == null) { purchaseResult(id, "error", billingReady ? "This item is not available yet" : "Google Play is not available"); if (billingReady) queryProducts(); return; }
            List<BillingFlowParams.ProductDetailsParams> items = new ArrayList<>();
            BillingFlowParams.ProductDetailsParams.Builder item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d);
            ProductDetails.OneTimePurchaseOfferDetails offer = firstOffer(d);
            if (offer != null && offer.getOfferToken() != null && !offer.getOfferToken().isEmpty()) item.setOfferToken(offer.getOfferToken());
            items.add(item.build());
            BillingResult r = billing.launchBillingFlow(activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(items).build());
            if (r.getResponseCode() == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) { purchaseResult(id, "owned", ""); restore(); }
            else if (r.getResponseCode() != BillingClient.BillingResponseCode.OK) purchaseResult(id, "error", "Google Play error " + r.getResponseCode());
        });
    }

    @Override public void onPurchasesUpdated(BillingResult result, List<Purchase> purchases) {
        int code = result.getResponseCode();
        if (code == BillingClient.BillingResponseCode.OK && purchases != null) {
            for (Purchase p : purchases) handle(p, true);
        } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
            purchaseResult("", "cancel", "");
        } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            purchaseResult("", "owned", "");
            restore();
        } else {
            purchaseResult("", "error", "Google Play error " + code);
            // An error (e.g. network) can arrive after Google Play actually took the payment: check owned purchases
            // now, so a completed purchase unlocks straight away instead of waiting for the next app start.
            restore();
        }
    }

    /** A purchase only unlocks once it is PURCHASED; it is acknowledged so Google does not refund it. */
    private void handle(Purchase p, boolean tellPage) {
        for (String id : p.getProducts()) {
            if (!PRODUCTS.contains(id)) continue;
            if (p.getPurchaseState() == Purchase.PurchaseState.PURCHASED) {
                if (!p.isAcknowledged()) acknowledge(p);
                if (tellPage) purchaseResult(id, "ok", "");
            } else if (p.getPurchaseState() == Purchase.PurchaseState.PENDING && tellPage) {
                purchaseResult(id, "pending", "");
            }
        }
    }

    private void acknowledge(Purchase p) { acknowledge(p, 0); }

    private void acknowledge(Purchase p, int attempt) {
        if (destroyed) return;
        final String token = p.getPurchaseToken();
        if (attempt == 0 && !acknowledging.add(token)) return;
        billing.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build(), r -> {
            int code = r.getResponseCode();
            Log.i(TAG, "Acknowledge (try " + (attempt + 1) + "): " + code);
            if (code == BillingClient.BillingResponseCode.OK) {
                acknowledging.remove(token);
            } else if (!destroyed && attempt < 5) {
                main.postDelayed(() -> acknowledge(p, attempt + 1), 2000L << attempt);
            } else {
                acknowledging.remove(token);
            }
        });
    }

    /** Startup sync and explicit restores have separate result channels. */
    void restore() { restore(null); }

    void restore(String requestId) {
        if (!billingReady) { restoreResult(requestId, "error", null); return; }
        billing.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build(), (result, purchases) -> {
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK || purchases == null) {
                Log.w(TAG, "Restore: " + result.getResponseCode());
                restoreResult(requestId, "error", null); return;
            }
            JSONArray owned = new JSONArray();
            Set<String> seen = new HashSet<>();
            for (Purchase p : purchases) {
                if (p.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                if (!p.isAcknowledged()) acknowledge(p);
                for (String id : p.getProducts()) if (PRODUCTS.contains(id) && seen.add(id)) owned.put(id);
            }
            if (requestId == null) call("cueLabOwned", owned.toString());
            else restoreResult(requestId, "ok", owned);
        });
    }

    private void restoreResult(String requestId, String state, JSONArray owned) {
        if (requestId == null) return;
        try {
            JSONObject value = new JSONObject().put("requestId", requestId).put("state", state);
            if (owned != null) value.put("owned", owned);
            call("cueLabRestore", value.toString());
        } catch (Exception error) { Log.w(TAG, "Restore response", error); }
    }

    private void purchaseResult(String id, String state, String message) {
        try { call("cueLabPurchase", new JSONObject().put("id", id).put("state", state).put("message", message).toString()); }
        catch (Exception ignored) { }
    }

    // ---------------- Ads ----------------

    /** Google's consent form (EEA/UK) first; ads are only requested once consent allows it. */
    private void startConsentAndAds() {
        consent = UserMessagingPlatform.getConsentInformation(activity);
        consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(),
                () -> UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, formError -> {
                    if (formError != null) Log.w(TAG, "Consent form: " + formError.getMessage());
                    if (consent.canRequestAds()) startAds();
                    call("cueLabStoreRefresh", "");
                }),
                error -> Log.w(TAG, "Consent update: " + error.getMessage()));
        if (consent.canRequestAds()) startAds();
    }

    private void startAds() {
        if (destroyed || !adsStarted.compareAndSet(false, true)) return;
        // Developer test device ID is set only in debug builds, never shipped in release builds.
        if (BuildConfig.DEBUG) {
            MobileAds.setRequestConfiguration(new RequestConfiguration.Builder()
                    .setTestDeviceIds(java.util.Arrays.asList("C25A25D1C40EFAB01AA8A9EF64E17AC2")).build());
        }
        new Thread(() -> MobileAds.initialize(activity, status -> main.post(() -> { loadInterstitial(); loadRewarded(); }))).start();
    }

    boolean privacyOptionsRequired() {
        return consent != null && consent.getPrivacyOptionsRequirementStatus() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
    }

    void showPrivacyOptions() {
        main.post(() -> UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> {
            if (error != null) Log.w(TAG, "Privacy options: " + error.getMessage());
            if (consent.canRequestAds()) startAds();
        }));
    }

    private void loadInterstitial() {
        if (destroyed) return;
        InterstitialAd.load(activity, BuildConfig.AD_INTERSTITIAL, new AdRequest.Builder().build(), new InterstitialAdLoadCallback() {
            @Override public void onAdLoaded(InterstitialAd ad) { interstitial = ad; interstitialRetry = 0; Log.i(TAG, "Interstitial ready"); }
            @Override public void onAdFailedToLoad(LoadAdError error) {
                interstitial = null; Log.w(TAG, "Interstitial load: " + error.getCode());
                main.postDelayed(() -> loadInterstitial(), Math.min(300000, 15000L << Math.min(5, interstitialRetry++)));
            }
        });
    }

    private void loadRewarded() {
        if (destroyed) return;
        RewardedAd.load(activity, BuildConfig.AD_REWARDED, new AdRequest.Builder().build(), new RewardedAdLoadCallback() {
            @Override public void onAdLoaded(RewardedAd ad) { rewarded = ad; rewardedRetry = 0; Log.i(TAG, "Rewarded ready"); }
            @Override public void onAdFailedToLoad(LoadAdError error) {
                rewarded = null; Log.w(TAG, "Rewarded load: " + error.getCode());
                main.postDelayed(() -> loadRewarded(), Math.min(300000, 15000L << Math.min(5, rewardedRetry++)));
            }
        });
    }

    /**
     * Shows a loaded ad. Returns false straight away when none is ready, so the
     * page can say so; otherwise the page hears back through cueLabAdFinished.
     */
    boolean showAd(String kind) {
        final boolean isRewarded = "rewarded".equals(kind);
        if (!isRewarded && !"interstitial".equals(kind)) return false;
        if (isRewarded ? rewarded == null : interstitial == null) return false;
        if (!adShowing.compareAndSet(false, true)) return false;
        main.post(() -> {
            final boolean[] earned = {false};
            FullScreenContentCallback done = new FullScreenContentCallback() {
                @Override public void onAdDismissedFullScreenContent() { finishAd(isRewarded, earned[0]); }
                @Override public void onAdFailedToShowFullScreenContent(AdError error) { Log.w(TAG, "Show: " + error.getCode()); finishAd(isRewarded, false); }
            };
            try {
                if (isRewarded) {
                    RewardedAd ad = rewarded; rewarded = null;
                    if (ad == null) { finishAd(true, false); return; }
                    ad.setFullScreenContentCallback(done);
                    ad.show(activity, reward -> earned[0] = true);
                } else {
                    InterstitialAd ad = interstitial; interstitial = null;
                    if (ad == null) { finishAd(false, false); return; }
                    ad.setFullScreenContentCallback(done);
                    ad.show(activity);
                }
            } catch (Exception error) {
                Log.w(TAG, "Ad show exception", error);
                finishAd(isRewarded, false);
            }
        });
        return true;
    }

    private void finishAd(boolean wasRewarded, boolean earned) {
        adShowing.set(false);
        Log.i(TAG, (wasRewarded ? "Rewarded" : "Interstitial") + " ad finished, reward earned: " + earned);
        call("cueLabAdFinished", earned ? "true" : "false");
        if (wasRewarded) loadRewarded(); else loadInterstitial();
    }

    // ---------------- Shared ----------------

    /** Calls a page callback with a JSON argument built here (never page text). */
    private void call(String fn, String json) {
        if (destroyed) return;
        main.post(() -> { if (!destroyed) page.evaluateJavascript("window." + fn + "&&window." + fn + "(" + json + ")", null); });
    }

    void destroy() {
        destroyed = true;
        main.removeCallbacksAndMessages(null);
        if (billing.isReady()) billing.endConnection();
    }
}
