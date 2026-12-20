#!/bin/bash
# Release 1.1.1 (iOS 1.0)
# Builds the Godot game for iPhone on a Mac (GitHub Actions macos runner):
# native physics for iPhone (xcframework) and the Godot iOS export (Xcode project); testflight.sh then signs and uploads.
# When IOS_PRESET="iOS prod", also compiles CueLabStore (StoreKit 2 + ATT + Google Mobile Ads v12 + UMP) and runs CocoaPods.
set -euo pipefail
GODOT_VERSION=4.7.2
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GAME="$ROOT/cue-lab-godot"
OUT="$GAME/build/artifacts"
IOS_PRESET="${IOS_PRESET:-iOS}"
IOS_OUT_DIR="${IOS_OUT_DIR:-builds/ios-testflight}"
mkdir -p "$OUT" "$ROOT/tools"
xcodebuild -version | tee "$OUT/xcode-version.txt"

# 1. Native physics (CueSim) for iPhone, one xcframework per target.
if [ ! -d "$ROOT/tools/godot-cpp" ]; then
  git clone https://github.com/godotengine/godot-cpp "$ROOT/tools/godot-cpp"
  git -C "$ROOT/tools/godot-cpp" checkout e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77
fi
cd "$GAME/native"
for T in template_debug template_release; do
  scons -j"$(sysctl -n hw.ncpu)" platform=ios arch=arm64 target=$T > "$OUT/scons-$T-device.log" 2>&1
  DEV=$(ls "$GAME"/bin/libcuesim.ios.$T.arm64.dylib)
  rm -rf "$GAME/bin/libcuesim.ios.$T.xcframework"
  xcodebuild -create-xcframework -library "$DEV" -output "$GAME/bin/libcuesim.ios.$T.xcframework"
done

# 1b. Native CueLabStore GDExtension bridge (iOS Production only — StoreKit 2 + ATT + AdMob/UMP).
rm -f "$GAME/cuelabstore.gdextension"
if [ "$IOS_PRESET" = "iOS prod" ]; then
  cd "$GAME/ios-plugin"
  for T in template_debug template_release; do
    scons -j"$(sysctl -n hw.ncpu)" platform=ios arch=arm64 target=$T > "$OUT/scons-store-$T-device.log" 2>&1
    SDEV=$(ls "$GAME"/bin/libcuelabstore.ios.$T.arm64.dylib)
    rm -rf "$GAME/bin/libcuelabstore.ios.$T.xcframework"
    xcodebuild -create-xcframework -library "$SDEV" -output "$GAME/bin/libcuelabstore.ios.$T.xcframework"
  done
  cp "$GAME/ios-plugin/cuelabstore.gdextension" "$GAME/cuelabstore.gdextension"
fi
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
rm -rf build/ios
mkdir -p build/ios "$IOS_OUT_DIR"
"$GODOT" --headless --path . --export-release "$IOS_PRESET" build/ios/CueLab.ipa > "$OUT/godot-export.log" 2>&1 || { tail -50 "$OUT/godot-export.log"; exit 1; }
rm -f "$GAME/cuelabstore.gdextension"

# 4. iOS Production only: inject CueLabStore.swift + Google Mobile Ads v12 & UMP via CocoaPods.
if [ "$IOS_PRESET" = "iOS prod" ]; then
  cp "$GAME/ios-plugin/CueLabStore.swift" "$GAME/build/ios/CueLab/CueLabStore.swift"
  ruby -e '
    require "xcodeproj"
    proj = Xcodeproj::Project.open("build/ios/CueLab.xcodeproj")
    target = proj.targets.find { |t| t.name == "CueLab" } || proj.targets.first
    group = proj.main_group.find_subpath("CueLab", true)
    file_ref = group.new_reference("CueLabStore.swift")
    target.source_build_phase.add_file_reference(file_ref)
    target.build_configurations.each do |cfg|
      cfg.build_settings["SWIFT_VERSION"] = "5.0"
      cfg.build_settings["IPHONEOS_DEPLOYMENT_TARGET"] = "15.0"
      flags = cfg.build_settings["OTHER_LDFLAGS"]
      flags = [flags].flatten.compact
      flags << "$(inherited)" unless flags.include?("$(inherited)")
      flags << "-ObjC" unless flags.include?("-ObjC")
      cfg.build_settings["OTHER_LDFLAGS"] = flags
    end
    proj.save
  '
  cat > "$GAME/build/ios/Podfile" <<'EOF'
platform :ios, '15.0'
target 'CueLab' do
  use_frameworks! :linkage => :static
  pod 'Google-Mobile-Ads-SDK', '~> 12.0'
end
EOF
  (cd "$GAME/build/ios" && pod install --repo-update) > "$OUT/pod-install.log" 2>&1 || { tail -60 "$OUT/pod-install.log"; exit 1; }
fi
ls build/ios | tee "$OUT/export-files.txt"
