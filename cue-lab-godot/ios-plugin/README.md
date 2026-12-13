# Cue Lab iOS Production Store & Ads Plugin (`ios-plugin/`)

Provides 1-to-1 `CueLabStore` parity on iOS (`ios_prod` export preset) matching `android-plugin/CueLabStore.java`:
- **StoreKit 2** (`CueLabStore.swift`): All 8 one-time products (`remove_ads`, `bank_guide`, `tcp`, `training_pack`, `cue_carbon`, `cue_diamond`, `cue_lab_pro`, `cue_lab_pro_launch`), localized `displayPrice`, `Transaction.currentEntitlements` sync, revocation handling, and `AppStore.sync()` Restore Purchases.
- **ATT (`AppTrackingTransparency`)**: Requests tracking permission cleanly on iOS 14.5+.
- **AdMob + UMP**: Ready to link `GoogleMobileAds` + `UserMessagingPlatform` SPM packages in the `ios-prod` Xcode build once you add your real iOS AdMob App ID & Ad Unit IDs in `export_presets.cfg` (`preset.4`) and `core/shop.gd` (`REAL_ADS_IOS`).

Note: `iOS` (TestFlight) keeps `Shop.enabled = false` so external testers can test everything freely until `iOS prod` is ready.
