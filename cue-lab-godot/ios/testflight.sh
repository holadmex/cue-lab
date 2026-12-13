#!/bin/bash
# Signed iPhone build uploaded to App Store Connect / TestFlight, from the Xcode project/workspace that build_ios.sh exported.
# Always packages an unsigned Device Farm .ipa (`build/artifacts/CueLab-DeviceFarm.ipa`) for AWS Device Farm iOS QA.
# Set IOS_UPLOAD=false to skip App Store Connect upload (e.g. for local/Device Farm QA only).
set -euo pipefail
GAME="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$GAME/build/artifacts"
IOS_UPLOAD="${IOS_UPLOAD:-true}"
IOS_TEST_ADS="${IOS_TEST_ADS:-false}"
IOS_TEST_DEVICE_IDS="${IOS_TEST_DEVICE_IDS:-}"
cd "$GAME"

# every upload needs a new build number: unique per stage so parallel TestFlight + ios-prod never collide
BUILD_NUM="${IOS_BUILD_NUM:-${GITHUB_RUN_NUMBER:-1}}"
PLIST=$(ls build/ios/CueLab/*-Info.plist | head -1)
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUM}" "$PLIST"
if [ "$IOS_TEST_ADS" = "true" ]; then
  /usr/libexec/PlistBuddy -c "Delete :CueLabUseTestAds" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CueLabUseTestAds bool true" "$PLIST"
else
  /usr/libexec/PlistBuddy -c "Delete :CueLabUseTestAds" "$PLIST" 2>/dev/null || true
fi
if [ -n "$IOS_TEST_DEVICE_IDS" ]; then
  /usr/libexec/PlistBuddy -c "Delete :CueLabTestDeviceIDs" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CueLabTestDeviceIDs array" "$PLIST"
  IFS=',' read -ra _TIDS <<< "$IOS_TEST_DEVICE_IDS"
  for _tid in "${_TIDS[@]}"; do
    _tid="$(echo "$_tid" | xargs)"
    [ -n "$_tid" ] && /usr/libexec/PlistBuddy -c "Add :CueLabTestDeviceIDs: string $_tid" "$PLIST"
  done
fi

# Use .xcworkspace when CocoaPods (iOS prod AdMob/UMP) generated one; otherwise .xcodeproj (TestFlight).
if [ -d "build/ios/CueLab.xcworkspace" ]; then
  XCODE_INPUT=(-workspace build/ios/CueLab.xcworkspace)
else
  XCODE_INPUT=(-project build/ios/CueLab.xcodeproj)
fi

# archived unsigned: a development profile would need a registered iPhone; the export below signs it for
# App Store distribution with Apple's cloud-managed certificate (no devices needed)
xcodebuild "${XCODE_INPUT[@]}" -scheme CueLab -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -archivePath build/CueLab.xcarchive \
  DEVELOPMENT_TEAM="${APPLE_TEAM_ID:-}" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  PROVISIONING_PROFILE_SPECIFIER="" PROVISIONING_PROFILE="" \
  archive > "$OUT/xcode-archive.log" 2>&1 || { tail -80 "$OUT/xcode-archive.log"; exit 1; }

# Package Device Farm .ipa (always forces Google Test Ads so AWS Device Farm iPhones never hit live AdMob units).
rm -rf build/devicefarm_pkg
mkdir -p build/devicefarm_pkg/Payload
cp -R build/CueLab.xcarchive/Products/Applications/CueLab.app build/devicefarm_pkg/Payload/
/usr/libexec/PlistBuddy -c "Delete :CueLabUseTestAds" build/devicefarm_pkg/Payload/CueLab.app/Info.plist 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CueLabUseTestAds bool true" build/devicefarm_pkg/Payload/CueLab.app/Info.plist
(cd build/devicefarm_pkg && zip -qry "$OUT/CueLab-DeviceFarm.ipa" Payload)
ls -lh "$OUT/CueLab-DeviceFarm.ipa"

if [ "$IOS_UPLOAD" != "true" ]; then
  echo "IOS_UPLOAD=false: skipped App Store Connect upload; CueLab-DeviceFarm.ipa is ready in build/artifacts/."
  exit 0
fi

for v in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do
  if [ -z "${!v:-}" ]; then echo "App Store Connect upload skipped: secret $v is not set"; exit 0; fi
done
KEY="$RUNNER_TEMP/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_KEY_P8" > "$KEY"
chmod 600 "$KEY"
trap 'rm -f "$KEY"' EXIT
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

cat > build/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${APPLE_TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><false/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath build/CueLab.xcarchive -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/upload "${AUTH[@]}" > "$OUT/testflight-upload.log" 2>&1 || { tail -80 "$OUT/testflight-upload.log"; exit 1; }
echo "Uploaded build ${GITHUB_RUN_NUMBER:-1} to App Store Connect; it shows in TestFlight/App Store Connect after Apple's processing (~10-30 min)."
