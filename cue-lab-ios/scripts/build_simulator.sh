#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts
xcodebuild -version | tee artifacts/xcode-version.txt
npm ci --ignore-scripts --no-audit --no-fund
npm run sync
xcodebuild -project ios/App/App.xcodeproj -scheme App -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  build > artifacts/build.log 2>&1
mkdir -p build/package/Payload
cp -R build/Build/Products/Debug-iphonesimulator/App.app build/package/Payload/CueLab.app
(cd build/package && zip -qry ../../artifacts/Cue-Lab-iOS-Simulator.ipa Payload)
python3 scripts/simulator_smoke.py
