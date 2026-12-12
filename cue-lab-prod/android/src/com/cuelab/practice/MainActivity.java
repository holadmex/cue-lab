package com.cuelab.practice;

import android.app.Activity;
import android.content.Intent;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.graphics.Bitmap;
import android.net.Uri;
import android.webkit.ValueCallback;
import android.app.AlertDialog;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebChromeClient;
import android.webkit.ConsoleMessage;
import android.util.Log;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.webkit.JavascriptInterface;
import org.json.JSONArray;
import android.content.res.AssetFileDescriptor;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Map;
import java.util.Collections;

public final class MainActivity extends Activity {
    private WebView game;

    private Store store;
    private ValueCallback<Uri[]> photoCallback;
    private static final String HOST = "appassets.androidplatform.net";
    // The only outside service the page may call over HTTPS (player accounts).
    // Everything else stays blocked; the page's CSP limits it the same way.
    private static final String ACCOUNTS_HOST = "cognito-idp.eu-west-2.amazonaws.com";
    // Invite links: https://cuelab.holadmex.online/j/CODE. The code is checked
    // against the strict 8-character format here, before it reaches the page.
    private static final java.util.regex.Pattern JOIN_CODE = java.util.regex.Pattern.compile("[A-HJ-NP-Z2-9]{8}");
    private String pendingJoin;
    private volatile boolean pageReady;
    // Set by the page once its own splash is actually on screen (two animation frames after it is drawn).
    private volatile boolean splashPainted;
    private final long startedAt = android.os.SystemClock.uptimeMillis();
    private void readJoin(Intent intent) {
        if (intent == null || intent.getData() == null) return;
        Uri link = intent.getData();
        if (!"https".equals(link.getScheme()) || !"cuelab.holadmex.online".equals(link.getHost())) return;
        String path = link.getPath();
        if (path == null || !path.startsWith("/j/")) return;
        String code = path.substring(3).toUpperCase(java.util.Locale.ROOT);
        if (!JOIN_CODE.matcher(code).matches()) return;
        pendingJoin = code;
        deliverJoin();
    }
    private void deliverJoin() {
        if (pendingJoin == null || !pageReady || game == null) return;
        String code = pendingJoin; pendingJoin = null;
        game.evaluateJavascript("window.cueLabJoin&&window.cueLabJoin('" + code + "')", null);
    }
    @Override protected void onNewIntent(Intent intent) { super.onNewIntent(intent); setIntent(intent); readJoin(intent); }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == 41 && photoCallback != null) {
            photoCallback.onReceiveValue(result == RESULT_OK && data != null && data.getData() != null ? new Uri[]{data.getData()} : null);
            photoCallback = null;
        }
    }
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (BuildConfig.DEBUG) WebView.setWebContentsDebuggingEnabled(true); // debug builds only, never the Play release
        game = new WebView(this);
        game.setKeepScreenOn(true);
        game.setBackgroundColor(0xff142522);
        game.getSettings().setJavaScriptEnabled(true);
        game.getSettings().setDomStorageEnabled(true);
        game.getSettings().setAllowFileAccess(false);
        game.getSettings().setAllowContentAccess(true);
        game.getSettings().setMediaPlaybackRequiresUserGesture(false);
        game.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                String path = request.getUrl().getPath();
                if ("https".equals(request.getUrl().getScheme()) && ACCOUNTS_HOST.equals(request.getUrl().getHost())) return null; // load normally
                if ("https".equals(request.getUrl().getScheme()) && HOST.equals(request.getUrl().getHost()) && path != null && path.startsWith("/assets/") && !path.contains("..")) {
                    String name = path.substring(8);
                    String mime = name.endsWith(".html") ? "text/html" : name.endsWith(".css") ? "text/css" : name.endsWith(".mjs") || name.endsWith(".js") ? "text/javascript" : name.endsWith(".svg") ? "image/svg+xml" : name.endsWith(".png") ? "image/png" : name.endsWith(".jpg") ? "image/jpeg" : name.endsWith(".webp") ? "image/webp" : name.endsWith(".mp4") ? "video/mp4" : name.endsWith(".mp3") ? "audio/mpeg" : "application/octet-stream";
                    try {
                        if (name.endsWith(".mp4")) {
                            AssetFileDescriptor afd = getAssets().openFd(name);
                            long total = afd.getLength();
                            long start = 0, end = total - 1;
                            String range = request.getRequestHeaders().get("Range");
                            if (range == null) range = request.getRequestHeaders().get("range");
                            boolean partial = range != null && range.matches("bytes=\\d+-\\d*");
                            if (partial) {
                                String[] parts = range.substring(6).split("-", -1);
                                try { start = Long.parseLong(parts[0]); if (!parts[1].isEmpty()) end = Math.min(end, Long.parseLong(parts[1])); }
                                catch (NumberFormatException invalid) { partial = false; start = 0; end = total - 1; }
                            }
                            Map<String, String> headers = new HashMap<>(); headers.put("Accept-Ranges", "bytes");
                            if (total <= 0 || start > end || start >= total) {
                                try { afd.close(); } catch (IOException ignored2) { }
                                headers.put("Content-Range", "bytes */" + total);
                                return new WebResourceResponse(mime, null, 416, "Range Not Satisfiable", headers, new ByteArrayInputStream(new byte[0]));
                            }
                            final long len = end - start + 1;
                            InputStream raw = afd.createInputStream();
                            long toSkip = start;
                            while (toSkip > 0) {
                                long skipped = raw.skip(toSkip);
                                if (skipped <= 0) break;
                                toSkip -= skipped;
                            }
                            InputStream bounded = new InputStream() {
                                private long rem = len;
                                @Override public int read() throws IOException {
                                    if (rem <= 0) return -1;
                                    int b = raw.read();
                                    if (b != -1) rem--;
                                    return b;
                                }
                                @Override public int read(byte[] b, int off, int count) throws IOException {
                                    if (rem <= 0) return -1;
                                    int n = raw.read(b, off, (int) Math.min(count, rem));
                                    if (n > 0) rem -= n;
                                    return n;
                                }
                                @Override public void close() throws IOException {
                                    try { raw.close(); } finally { afd.close(); }
                                }
                            };
                            headers.put("Content-Length", String.valueOf(len));
                            if (partial) headers.put("Content-Range", "bytes " + start + "-" + end + "/" + total);
                            return new WebResourceResponse(mime, null, partial ? 206 : 200, partial ? "Partial Content" : "OK", headers, bounded);
                        }
                        return new WebResourceResponse(mime, "UTF-8", 200, "OK", Collections.singletonMap("Cache-Control", "no-store"), getAssets().open(name));
                    } catch (IOException ignored) { }
                }
                return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
            }
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                if (HOST.equals(url.getHost()) && "https".equals(url.getScheme())) return false;
                // Only links the player taps (privacy policy, email) leave the app, and
                // they open in the browser or email app, never inside the game view.
                if (request.hasGesture() && (("https".equals(url.getScheme()) && "cuelab.holadmex.online".equals(url.getHost())) || "mailto".equals(url.getScheme()))) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, url)); } catch (Exception ignored) { }
                }
                return true;
            }
            @Override public void onPageFinished(WebView view, String url) {
                view.evaluateJavascript("document.getElementById('fullscreen').hidden=true;", null);
                pageReady = true; deliverJoin();
                Log.i("CueLab", "Bundled practice page loaded");
            }
        });
        game.setWebChromeClient(new WebChromeClient() {
            @Override public Bitmap getDefaultVideoPoster() {
                return Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888);
            }

            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (photoCallback != null) photoCallback.onReceiveValue(null);
                photoCallback = callback;
                Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                picker.addCategory(Intent.CATEGORY_OPENABLE); picker.setType("image/*");
                try { startActivityForResult(picker, 41); }
                catch (Exception error) { photoCallback.onReceiveValue(null); photoCallback = null; }
                return true;
            }

            @Override public boolean onConsoleMessage(ConsoleMessage message) {
                if (message.messageLevel() == ConsoleMessage.MessageLevel.ERROR) Log.e("CueLab", "Web error: " + message.message() + " line " + message.lineNumber());
                return true;
            }
        });
        // Android WebView ignores navigator.vibrate, so turn alerts use this bridge.
        game.addJavascriptInterface(new Object() {
            @JavascriptInterface public void splashPainted() {
                // The page has drawn its splash, but the WebView may not have handed that frame to
                // Android yet. Release the system splash only once the WebView confirms its next
                // draw contains it, so no blank frame shows between the two splashes.
                runOnUiThread(new Runnable() { public void run() {
                    if (splashPainted || game == null) return;
                    Log.i("CueLab", "Page splash drawn after " + (android.os.SystemClock.uptimeMillis() - startedAt) + " ms");
                    game.postVisualStateCallback(1, new WebView.VisualStateCallback() {
                        @Override public void onComplete(long requestId) {
                            splashPainted = true;
                            View content = findViewById(android.R.id.content);
                            if (content != null) content.invalidate();
                        }
                    });
                }});
            }
            @JavascriptInterface public void vibrate(String pattern) {
                try {
                    Vibrator vibrator = (Vibrator) getSystemService(VIBRATOR_SERVICE);
                    if (vibrator == null || !vibrator.hasVibrator()) return;
                    JSONArray steps = new JSONArray(pattern);
                    int count = Math.min(steps.length(), 9);
                    long[] timings = new long[count + 1];
                    for (int i = 0; i < count; i++) timings[i + 1] = Math.max(0, Math.min(400, steps.getLong(i)));
                    vibrator.vibrate(VibrationEffect.createWaveform(timings, -1));
                } catch (Exception ignored) { }
            }
            // Share an invite through Android's share sheet: short plain text only.
            // Copies a game code (8 letters/numbers only) to the clipboard.
            @JavascriptInterface public boolean copyCode(final String code) {
                if (code == null || !JOIN_CODE.matcher(code).matches()) return false;
                runOnUiThread(new Runnable() { public void run() {
                    ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                    if (cm != null) cm.setPrimaryClip(ClipData.newPlainText("Cue Lab code", code));
                }});
                return true;
            }
            @JavascriptInterface public void share(final String text) {
                if (text == null || text.length() > 400) return;
                runOnUiThread(new Runnable() { public void run() {
                    Intent send = new Intent(Intent.ACTION_SEND);
                    send.setType("text/plain");
                    send.putExtra(Intent.EXTRA_TEXT, text);
                    try { startActivity(Intent.createChooser(send, "Invite a friend")); } catch (Exception ignored) { }
                }});
            }
            // Google Play Billing and AdMob (see Store). Product IDs are checked there.
            @JavascriptInterface public boolean showAd(String kind) { return store != null && store.showAd(kind); }
            @JavascriptInterface public boolean billingReady() { return store != null && store.billingReady(); }
            @JavascriptInterface public void buy(final String id) { if (store != null && id != null && Store.PRODUCTS.contains(id)) store.buy(id); }
            @JavascriptInterface public void loadProducts() { if (store != null) runOnUiThread(new Runnable() { public void run() { store.queryProducts(); } }); }
            @JavascriptInterface public void restorePurchases(String requestId) {
                if (requestId == null || !requestId.matches("[0-9]{1,12}")) return;
                runOnUiThread(() -> { if (store != null) store.restore(requestId); });
            }
            @JavascriptInterface public void restore() { if (store != null) runOnUiThread(new Runnable() { public void run() { store.restore(); } }); }
            @JavascriptInterface public boolean privacyOptionsRequired() { return store != null && store.privacyOptionsRequired(); }
            @JavascriptInterface public void showPrivacyOptions() { if (store != null) store.showPrivacyOptions(); }
            // Install date (ms) for the first-week launch offer; 0 if unknown.
            @JavascriptInterface public long firstInstallTime() { try { return getPackageManager().getPackageInfo(getPackageName(), 0).firstInstallTime; } catch (Exception e) { return 0; } }
        }, "CueLabNative");
        // A plain cover in the splash colour sits over the game when the system splash goes.
        // Android does not draw the WebView while the system splash holds the screen, so its
        // first frames afterwards can be blank; the cover hides them, then fades to show the
        // page's own splash once the WebView has been drawing for a moment.
        final android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.addView(game, new android.widget.FrameLayout.LayoutParams(-1, -1));
        final View cover = new View(this);
        cover.setBackgroundColor(0xff142522);
        root.addView(cover, new android.widget.FrameLayout.LayoutParams(-1, -1));
        setContentView(root);
        hideBars();
        // Keep the system splash up until the page (with its own splash) has loaded,
        // so the player never sees a half-built screen. Never longer than 3 seconds.
        final View content = findViewById(android.R.id.content);
        content.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener() {
            @Override public boolean onPreDraw() {
                // Hand over only when the page's splash has been painted, so there is never a
                // plain-colour frame between the two splashes. Never longer than 3 seconds.
                if (splashPainted || android.os.SystemClock.uptimeMillis() - startedAt > 3000) { content.getViewTreeObserver().removeOnPreDrawListener(this); liftCover(root, cover); Log.i("CueLab", "System splash released after " + (android.os.SystemClock.uptimeMillis() - startedAt) + " ms" + (splashPainted ? "" : " (time limit)")); return true; }
                return false;
            }
        });
        store = new Store(this, game);
        // Android 13+ back gesture (Android 16 no longer calls onBackPressed for this target).
        if (android.os.Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, new android.window.OnBackInvokedCallback() { public void onBackInvoked() { handleBack(); } });
        game.loadUrl("https://" + HOST + "/assets/index.html");
        readJoin(getIntent());
    }
    private void liftCover(final android.widget.FrameLayout root, final View cover) {
        root.postDelayed(new Runnable() { public void run() {
            cover.animate().alpha(0f).setDuration(220).withEndAction(new Runnable() { public void run() {
                root.removeView(cover);
                Log.i("CueLab", "Start cover lifted after " + (android.os.SystemClock.uptimeMillis() - startedAt) + " ms");
            }}).start();
        }}, 350);
    }
    private void hideBars() {
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            WindowInsetsController controls = getWindow().getInsetsController();
            if (controls != null) {
                controls.hide(WindowInsets.Type.systemBars());
                controls.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        }
    }
    @Override public void onWindowFocusChanged(boolean focus) { super.onWindowFocusChanged(focus); if (focus) hideBars(); }
    @Override public void onBackPressed() { handleBack(); }
    private void handleBack() {
        if (game == null || !pageReady) { confirmExit(); return; }
        game.evaluateJavascript("window.cueLabBack?window.cueLabBack():false", value -> {
            if (!"true".equals(value)) confirmExit();
        });
    }
    private void confirmExit() {
        new AlertDialog.Builder(this).setTitle("Exit Cue Lab?").setMessage("Close Cue Lab?").setNegativeButton("Stay", new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int w) { hideBars(); } }).setPositiveButton("Exit", new android.content.DialogInterface.OnClickListener() { public void onClick(android.content.DialogInterface d, int w) { finish(); } }).show();
    }
    // Tell the page first, so it stops every sound and pauses the shot clock straight away.
    @Override protected void onPause() { super.onPause(); if (game != null) { game.evaluateJavascript("window.cueLabHidden&&window.cueLabHidden(true)", null); game.onPause(); } }
    @Override protected void onResume() { super.onResume(); if (game != null) { game.onResume(); game.evaluateJavascript("window.cueLabHidden&&window.cueLabHidden(false)", null); } }
    @Override protected void onDestroy() { if (store != null) store.destroy(); if (game != null) game.destroy(); super.onDestroy(); }
}
