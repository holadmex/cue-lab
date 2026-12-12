#!/bin/bash
# Builds the Godot game for iPhone on a Mac (GitHub Actions macos runner):
# native physics for device + simulator (xcframework), Godot iOS export (Xcode project),
# an unsigned x86_64 simulator app (Godot 4.7.2 ships its simulator engine for Intel only; the Mac runs it under Rosetta) packaged as an .ipa for AWS Device Farm, and a simulator smoke run.
set -euo pipefail
GODOT_VERSION=4.7.2
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GAME="$ROOT/cue-lab-godot"
OUT="$GAME/build/artifacts"
mkdir -p "$OUT" "$ROOT/tools"
xcodebuild -version | tee "$OUT/xcode-version.txt"

# 1. Native physics (CueSim) for iPhone and the iPhone simulator, joined into one xcframework per target.
if [ ! -d "$ROOT/tools/godot-cpp" ]; then
  git clone --depth 1 --branch godot-4.5-stable https://github.com/godotengine/godot-cpp "$ROOT/tools/godot-cpp"
fi
cd "$GAME/native"
for T in template_debug template_release; do
  scons -j"$(sysctl -n hw.ncpu)" platform=ios arch=arm64 target=$T > "$OUT/scons-$T-device.log" 2>&1
  scons -j"$(sysctl -n hw.ncpu)" platform=ios arch=x86_64 ios_simulator=yes target=$T > "$OUT/scons-$T-sim.log" 2>&1
  DEV=$(ls "$GAME"/bin/libcuesim.ios.$T.arm64.dylib)
  SIM=$(ls "$GAME"/bin/libcuesim.ios.$T.x86_64.simulator.dylib)
  rm -rf "$GAME/bin/libcuesim.ios.$T.xcframework"
  xcodebuild -create-xcframework -library "$DEV" -library "$SIM" -output "$GAME/bin/libcuesim.ios.$T.xcframework"
done
ls -la "$GAME/bin" | tee "$OUT/native-libs.txt"

# 2. Godot editor + iOS export template.
cd "$ROOT/tools"
if [ ! -d Godot.app ]; then
  curl -sSLo godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_macos.universal.zip"
  unzip -q godot.zip && rm godot.zip
fi
TPL="$HOME/Library/Application Support/Godot/export_templates/${GODOT_VERSION}.stable"
if [ ! -f "$TPL/ios.zip" ]; then
  curl -sSLo tpl.tpz "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"
  unzip -q tpl.tpz templates/ios.zip templates/version.txt && rm tpl.tpz
  mkdir -p "$TPL" && mv templates/* "$TPL/"
fi
GODOT="$ROOT/tools/Godot.app/Contents/MacOS/Godot"

# 3. Export the Xcode project (team id from the APPLE_TEAM_ID secret when set; unsigned builds don't use it).
cd "$GAME"
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  sed -i '' "s/application\/app_store_team_id=\".*\"/application\/app_store_team_id=\"$APPLE_TEAM_ID\"/" export_presets.cfg
fi
"$GODOT" --headless --path . --import > "$OUT/godot-import.log" 2>&1 || true
mkdir -p build/ios
"$GODOT" --headless --path . --export-release "iOS" build/ios/CueLab.ipa > "$OUT/godot-export.log" 2>&1 || { tail -50 "$OUT/godot-export.log"; exit 1; }
ls build/ios | tee "$OUT/export-files.txt"

# 4. Unsigned x86_64 simulator app (Device Farm "iPhone Simulator" sessions take this .ipa).
xcodebuild -project build/ios/CueLab.xcodeproj -scheme CueLab -configuration Release \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/xcode \
  CODE_SIGNING_ALLOWED=NO ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO build > "$OUT/xcode-build.log" 2>&1 || { tail -80 "$OUT/xcode-build.log"; exit 1; }
APP=$(ls -d build/xcode/Build/Products/Release-iphonesimulator/*.app | head -1)
rm -rf build/package && mkdir -p build/package/Payload
cp -R "$APP" build/package/Payload/
(cd build/package && zip -qry "$OUT/Cue-Lab-Godot-iOS-Simulator.ipa" Payload)

softwareupdate --install-rosetta --agree-to-license > /dev/null 2>&1 || true
# 5. Smoke run on the Mac's own iPhone simulator: launch, let it run, screenshots + console + video.
python3 "$GAME/ios/simulator_smoke.py" "$APP"
