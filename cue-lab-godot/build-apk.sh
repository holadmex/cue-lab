#!/usr/bin/env bash
# Builds the Godot test APK signed with the Cue Lab upload key (.private/cue-lab-signing, outside git).
# The key path and password go to Godot through environment variables only, never into export_presets.cfg.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
KEYS="$ROOT/.private/cue-lab-signing"
GODOT="$ROOT/tools/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64"
BT="$ROOT/tools/android-sdk/build-tools/36.0.0"
export PATH="$ROOT/tools/android-build/java/usr/lib/jvm/java-21-openjdk-amd64/bin:$PATH"
# Gradle build (the CueLabStore plugin): Gradle and its downloads use the system CA certificates, like cue-lab-prod.
export JAVA_HOME="$ROOT/tools/android-build/java/usr/lib/jvm/java-21-openjdk-amd64"
TRUST="$ROOT/tools/android-build/java/cacerts.p12"
export JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=$TRUST -Djavax.net.ssl.trustStorePassword=changeit -Djavax.net.ssl.trustStoreType=PKCS12"
# the plugin AAR is rebuilt from android-plugin/ each time, so the APK always has the current Java
(cd "$HERE/android-plugin" && "$ROOT/tools/gradle-9.9.2/bin/gradle" --no-daemon -q copyAar)
OUT="${1:-$HERE/builds/android-local/cue-lab-local.apk}"
OUT="$(realpath -m "$OUT")"
# second argument: export preset ("Android prod" -> .aab, "Android local" -> offline .apk, "Android test" -> test .apk)
PRESET="${2:-Android local}"
mkdir -p "$(dirname "$OUT")"
# build identity in the app's log (CUELAB_BUILD): the commit it was built from, "+changes" when the tree was not clean
ID="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
[ -z "$(git -C "$ROOT" status --porcelain -- cue-lab-godot 2>/dev/null)" ] || ID="$ID+changes"   # untracked files count too
printf 'const ID := "%s %s"\n' "$ID" "$(date -u +%Y-%m-%dT%H:%MZ)" > "$HERE/core/build_id.gd"
trap 'rm -f "$HERE/core/build_id.gd" "$HERE/core/build_id.gd.uid"' EXIT   # only this build has it (editor and desktop runs say "editor")
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KEYS/cue-lab.jks"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="cuelab"
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(tr -d '\r\n' < "$KEYS/password.txt")"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
"$GODOT" --headless --path "$HERE" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$HERE" --export-release "$PRESET" "$OUT" 2>&1 | grep -vE "^\s*$" | tail -40
[ -s "$OUT" ] || { echo "EXPORT FAILED"; exit 1; }
if [[ "$OUT" == *.apk ]]; then
	# No app icon on Android's own launch screen (user 2026-12-11): swap in a transparent one, then realign and re-sign.
	(cd "$HERE/android-res" && zip -q -0 "$OUT" res/drawable/splash_icon.webp)
	"$BT/zipalign" -f -P 16 4 "$OUT" "$OUT.aligned"
	mv "$OUT.aligned" "$OUT"
	"$BT/apksigner" sign --ks "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" --ks-key-alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" \
		--ks-pass env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD "$OUT"
	rm -f "$OUT.idsig"
	unset GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
	"$BT/zipalign" -c -P 16 4 "$OUT"
	"$BT/apksigner" verify --print-certs "$OUT" | grep -E 'Signer #1 certificate (DN|SHA-256)'
	echo "APK: $OUT"
else
	unset GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
	echo "AAB: $OUT"
fi
