#!/bin/bash
# Signed iPhone build uploaded to TestFlight (internal testers), from the Xcode project that build_ios.sh exported.
# Signing is automatic through the App Store Connect API key (Xcode cloud-managed certificates), so no
# certificate or profile files are kept anywhere. Needs these GitHub secrets:
#   APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (the .p8 file's text)
# Never submits for App Store review: it only uploads a build to App Store Connect / TestFlight.
# Runs only for commits whose message has [testflight], or a manual run of the workflow.
set -euo pipefail
GAME="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$GAME/build/artifacts"
cd "$GAME"
for v in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do
  if [ -z "${!v:-}" ]; then echo "TestFlight upload skipped: secret $v is not set"; exit 0; fi
done
KEY="$RUNNER_TEMP/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_KEY_P8" > "$KEY"
chmod 600 "$KEY"
trap 'rm -f "$KEY"' EXIT
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# every upload needs a new build number: the workflow run number
PLIST=$(ls build/ios/CueLab/*-Info.plist | head -1)
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${GITHUB_RUN_NUMBER:-1}" "$PLIST"

# archived unsigned: a development profile would need a registered iPhone; the export below signs it for
# App Store distribution with Apple's cloud-managed certificate (no devices needed)
xcodebuild -project build/ios/CueLab.xcodeproj -scheme CueLab -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -archivePath build/CueLab.xcarchive \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  PROVISIONING_PROFILE_SPECIFIER="" PROVISIONING_PROFILE="" \
  archive > "$OUT/xcode-archive.log" 2>&1 || { tail -80 "$OUT/xcode-archive.log"; exit 1; }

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
  <key>testFlightInternalTestingOnly</key><false/>   <!-- external testers too (Beta App Review); true locks a build to internal only -->
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath build/CueLab.xcarchive -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/upload "${AUTH[@]}" > "$OUT/testflight-upload.log" 2>&1 || { tail -80 "$OUT/testflight-upload.log"; exit 1; }
echo "Uploaded build ${GITHUB_RUN_NUMBER:-1} to App Store Connect; it shows in TestFlight after Apple's processing (~10-30 min)."
