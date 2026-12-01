Cue Lab — iOS simulator preview

This reuses cue-lab-prod/dist in a Capacitor 8 WKWebView shell. Android assets are unchanged. iOS supports landscape, the existing logo/loading screen, offline bundled gameplay and tutorials, and pauses the game when the scene loses focus. The shared shot planner runs in JavaScriptCore on a native background queue because WebKit blocks workers from the bundled custom-scheme origin.

Preview limitations: Apple purchases/restore, iOS rewarded ads, haptics, native invitations and universal-link registration are not integrated. Store buttons remain hidden when no purchase bridge exists. Unavailable purchase/ad messages say so. No paid rewards or successful restores are simulated. This is not an App Store release.

Local preparation (Linux or macOS):
  npm ci --prefix cue-lab-ios --ignore-scripts
  npm run sync --prefix cue-lab-ios

Mac build and simulator checks (no Apple signing account):
  bash cue-lab-ios/scripts/build_simulator.sh

Open ios/App/App.xcodeproj in Xcode, select the App scheme and an iPhone simulator. The automatic Mac workflow selects Xcode 26, compiles arm64 for iphonesimulator, launches it, and captures the real simulator screen and WKWebView checks. The explicit -CueLabSmoke argument enables DEBUG-only UI checks; it is not needed to use the game. The simulator IPA does not install on physical iPhones.

Cloud preview lives on codex/ios-preview; build results and a simulator IPA are published to the private codex/ios-preview-results branch and GitHub Actions artifacts. No AWS credentials or Apple signing material are sent to GitHub. The workflow does not publish the website or change the Android app.

AWS Device Farm: infra/devicefarm-policy.json grants cuelab-deployer test access scoped to the dedicated Cue Lab project in us-west-2. Device discovery has the global resource scope required by AWS. It grants no IAM modification, subscription purchases, device reservation or project deletion. The default automated test timeout is ten minutes. Remote sessions must be stopped after use. Simulator sessions are metered.
