# Keep WebView @JavascriptInterface bridge methods and annotations for R8 release builds.
-keepattributes JavascriptInterface,*Annotation*
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class com.cuelab.practice.MainActivity$* {
    @android.webkit.JavascriptInterface <methods>;
}
