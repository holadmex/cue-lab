import Foundation
import StoreKit
import AppTrackingTransparency
import UIKit

#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// Native iOS StoreKit 2 + ATT + Google Mobile Ads v12 + UMP bridge for Cue Lab (`ios_prod`).
/// Mirrors `CueLabStore.java` 1-to-1 so `core/shop.gd` shares identical business logic across Android & iOS.
@objc(CueLabStoreIOS)
public final class CueLabStoreIOS: NSObject {
    @objc public static let shared = CueLabStoreIOS()

    private static let productIDs: Set<String> = [
        "remove_ads", "ai_coach", "bank_guide", "tcp", "training_pack",
        "cue_carbon", "cue_diamond", "cue_lab_pro", "cue_lab_pro_launch"
    ]
    private static let testInterstitialUnitID = "ca-app-pub-3940256099942544/4411468910"
    private static let testRewardedUnitID = "ca-app-pub-3940256099942544/1712485313"
    private static let adMaxAgeSec: CFTimeInterval = 50.0 * 60.0

    private var products: [String: Product] = [:]
    private var updatesTask: Task<Void, Never>?
    private var emitEvent: ((String, String) -> Void)?
    private var interstitialUnitID = ""
    private var rewardedUnitID = ""
    private let adLock = NSLock()
    private var adsStarted = false
    private var adsReady = false
    private var pendingInterstitialPreload = false
    private var pendingRewardedPreload = false
    private var adShowing = false
    private var pendingAdKind = ""
    private var rewardEarned = false

    #if canImport(GoogleMobileAds)
    private var interstitialAd: InterstitialAd?
    private var rewardedAd: RewardedAd?
    private var interstitialAt: CFTimeInterval = 0
    private var rewardedAt: CFTimeInterval = 0
    private var interstitialRetry = 0
    private var rewardedRetry = 0
    private var loadingInterstitial = false
    private var loadingRewarded = false
    #endif

    @objc public func configure(emitter: @escaping (String, String) -> Void) {
        self.emitEvent = emitter
    }

    @objc public func start(interstitialId: String, rewardedId: String) {
        let forceTestAds = (Bundle.main.object(forInfoDictionaryKey: "CueLabUseTestAds") as? Bool) == true
        self.interstitialUnitID = forceTestAds ? Self.testInterstitialUnitID : interstitialId
        self.rewardedUnitID = forceTestAds ? Self.testRewardedUnitID : rewardedId

        updatesTask?.cancel()
        updatesTask = Task { [weak self] in
            await self?.loadProducts()
            await self?.syncEntitlements(requestId: nil)
            for await verification in Transaction.updates {
                guard let self else { return }
                if case .verified(let tx) = verification {
                    await tx.finish()
                    await self.syncEntitlements(requestId: nil)
                }
            }
        }

        // Request ATT consent once the app is active, then run UMP consent + MobileAds start.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self else { return }
            if #available(iOS 14.5, *) {
                ATTrackingManager.requestTrackingAuthorization { _ in
                    DispatchQueue.main.async {
                        self.requestConsentAndStartAds()
                    }
                }
            } else {
                self.requestConsentAndStartAds()
            }
        }
    }

    @objc public func firstInstallTime() -> Int64 {
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let attrs = try? FileManager.default.attributesOfItem(atPath: docs.path),
           let created = attrs[.creationDate] as? Date {
            return Int64(created.timeIntervalSince1970 * 1000.0)
        }
        return 0
    }

    @objc public func buy(_ productId: String) {
        guard Self.productIDs.contains(productId) else { return }
        Task { [weak self] in
            guard let self else { return }
            if self.products[productId] == nil {
                await self.loadProducts()
            }
            guard let product = self.products[productId] else {
                self.sendJSON("purchase", ["id": productId, "state": "error", "message": "Product not available yet"])
                return
            }
            do {
                let result = try await product.purchase()
                switch result {
                case .success(let verification):
                    if case .verified(let tx) = verification {
                        await tx.finish()
                        self.sendJSON("purchase", ["id": productId, "state": "ok", "message": ""])
                        await self.syncEntitlements(requestId: nil)
                    } else {
                        self.sendJSON("purchase", ["id": productId, "state": "error", "message": "Unverified transaction"])
                    }
                case .pending:
                    self.sendJSON("purchase", ["id": productId, "state": "pending", "message": ""])
                case .userCancelled:
                    self.sendJSON("purchase", ["id": productId, "state": "cancel", "message": ""])
                @unknown default:
                    self.sendJSON("purchase", ["id": productId, "state": "error", "message": "Unknown purchase result"])
                }
            } catch {
                self.sendJSON("purchase", ["id": productId, "state": "error", "message": error.localizedDescription])
            }
        }
    }

    @objc public func restore(_ requestId: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await AppStore.sync()
                await self.syncEntitlements(requestId: requestId)
            } catch {
                self.sendJSON("restore", ["requestId": requestId, "state": "error"])
            }
        }
    }

    @objc public func preloadAd(_ kind: String) {
        #if canImport(GoogleMobileAds)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.adLock.lock()
            let started = self.adsReady
            if !started {
                if kind == "interstitial" { self.pendingInterstitialPreload = true }
                else if kind == "rewarded" { self.pendingRewardedPreload = true }
                self.adLock.unlock()
                return
            }
            if kind == "interstitial" {
                if self.isStale(self.interstitialAt) { self.interstitialAd = nil }
                let need = (self.interstitialAd == nil)
                self.adLock.unlock()
                if need { self.loadInterstitial() }
            } else if kind == "rewarded" {
                if self.isStale(self.rewardedAt) { self.rewardedAd = nil }
                let need = (self.rewardedAd == nil)
                self.adLock.unlock()
                if need { self.loadRewarded() }
            } else {
                self.adLock.unlock()
            }
        }
        #endif
    }

    private func isStale(_ loadedAt: CFTimeInterval) -> Bool {
        return loadedAt <= 0 || (CACurrentMediaTime() - loadedAt) >= Self.adMaxAgeSec
    }

    @objc public func showAd(_ kind: String) -> Bool {
        #if canImport(GoogleMobileAds)
        adLock.lock()
        guard !adShowing else {
            adLock.unlock()
            return false
        }
        if kind == "interstitial" {
            guard let ad = interstitialAd, !isStale(interstitialAt) else {
                interstitialAd = nil
                adLock.unlock()
                DispatchQueue.main.async { [weak self] in self?.loadInterstitial() }
                return false
            }
            adShowing = true
            interstitialAd = nil
            pendingAdKind = "interstitial"
            rewardEarned = false
            adLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self, let vc = self.topViewController() else {
                    self?.adLock.lock()
                    self?.adShowing = false
                    self?.pendingAdKind = ""
                    self?.adLock.unlock()
                    self?.send("ad_finished", "false")
                    return
                }
                ad.fullScreenContentDelegate = self
                ad.present(from: vc)
            }
            return true
        } else if kind == "rewarded" {
            guard let ad = rewardedAd, !isStale(rewardedAt) else {
                rewardedAd = nil
                adLock.unlock()
                DispatchQueue.main.async { [weak self] in self?.loadRewarded() }
                return false
            }
            adShowing = true
            rewardedAd = nil
            pendingAdKind = "rewarded"
            rewardEarned = false
            adLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self, let vc = self.topViewController() else {
                    self?.adLock.lock()
                    self?.adShowing = false
                    self?.pendingAdKind = ""
                    self?.adLock.unlock()
                    self?.send("ad_finished", "false")
                    return
                }
                ad.fullScreenContentDelegate = self
                ad.present(from: vc) { [weak self] in
                    guard let self else { return }
                    self.adLock.lock()
                    self.rewardEarned = true
                    self.adLock.unlock()
                }
            }
            return true
        }
        adLock.unlock()
        return false
        #else
        return false
        #endif
    }

    @objc public func privacyOptionsRequired() -> Bool {
        #if canImport(UserMessagingPlatform)
        return ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        #else
        return false
        #endif
    }

    @objc public func showPrivacyOptions() {
        #if canImport(UserMessagingPlatform)
        DispatchQueue.main.async { [weak self] in
            guard let self, let vc = self.topViewController() else { return }
            ConsentForm.presentPrivacyOptionsForm(from: vc) { [weak self] _ in
                self?.send("refresh", "{}")
            }
        }
        #endif
    }

    // MARK: - Consent & Google Mobile Ads v12

    private func requestConsentAndStartAds() {
        #if canImport(UserMessagingPlatform)
        let params = RequestParameters()
        params.isTaggedForUnderAgeOfConsent = false
        ConsentInformation.shared.requestConsentInfoUpdate(with: params) { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async {
                ConsentForm.loadAndPresentIfRequired(from: self.topViewController()) { [weak self] _ in
                    guard let self else { return }
                    self.send("refresh", "{}")
                    if ConsentInformation.shared.canRequestAds {
                        self.startMobileAdsIfNeeded()
                    }
                }
            }
        }
        if ConsentInformation.shared.canRequestAds {
            startMobileAdsIfNeeded()
        }
        #else
        startMobileAdsIfNeeded()
        send("refresh", "{}")
        #endif
    }

    private func startMobileAdsIfNeeded() {
        #if canImport(GoogleMobileAds)
        adLock.lock()
        guard !adsStarted else {
            adLock.unlock()
            return
        }
        adsStarted = true
        adLock.unlock()
        if let testIDs = Bundle.main.object(forInfoDictionaryKey: "CueLabTestDeviceIDs") as? [String], !testIDs.isEmpty {
            MobileAds.shared.requestConfiguration.testDeviceIdentifiers = testIDs
        }
        MobileAds.shared.start { [weak self] _ in
            guard let self else { return }
            self.adLock.lock()
            self.adsReady = true
            let needI = self.pendingInterstitialPreload
            let needR = self.pendingRewardedPreload
            self.pendingInterstitialPreload = false
            self.pendingRewardedPreload = false
            self.adLock.unlock()
            if needI { self.loadInterstitial() }
            if needR { self.loadRewarded() }
        }
        #endif
    }

    #if canImport(GoogleMobileAds)
    private func loadInterstitial() {
        adLock.lock()
        guard !interstitialUnitID.isEmpty, !loadingInterstitial, interstitialAd == nil else {
            adLock.unlock()
            return
        }
        loadingInterstitial = true
        let unit = interstitialUnitID
        adLock.unlock()
        InterstitialAd.load(with: unit, request: Request()) { [weak self] ad, error in
            guard let self else { return }
            self.adLock.lock()
            self.loadingInterstitial = false
            if let ad, error == nil {
                self.interstitialAd = ad
                self.interstitialAt = CACurrentMediaTime()
                self.interstitialRetry = 0
                ad.fullScreenContentDelegate = self
                self.adLock.unlock()
            } else {
                self.interstitialAd = nil
                let delay = min(300.0, 15.0 * pow(2.0, Double(min(5, self.interstitialRetry))))
                self.interstitialRetry += 1
                self.adLock.unlock()
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.loadInterstitial()
                }
            }
        }
    }

    private func loadRewarded() {
        adLock.lock()
        guard !rewardedUnitID.isEmpty, !loadingRewarded, rewardedAd == nil else {
            adLock.unlock()
            return
        }
        loadingRewarded = true
        let unit = rewardedUnitID
        adLock.unlock()
        RewardedAd.load(with: unit, request: Request()) { [weak self] ad, error in
            guard let self else { return }
            self.adLock.lock()
            self.loadingRewarded = false
            if let ad, error == nil {
                self.rewardedAd = ad
                self.rewardedAt = CACurrentMediaTime()
                self.rewardedRetry = 0
                ad.fullScreenContentDelegate = self
                self.adLock.unlock()
            } else {
                self.rewardedAd = nil
                let delay = min(300.0, 15.0 * pow(2.0, Double(min(5, self.rewardedRetry))))
                self.rewardedRetry += 1
                self.adLock.unlock()
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.loadRewarded()
                }
            }
        }
    }
    #endif

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        var top = root
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    // MARK: - StoreKit 2

    private func loadProducts() async {
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            var priceMap: [String: [String: String]] = [:]
            for p in loaded {
                self.products[p.id] = p
                priceMap[p.id] = ["price": p.displayPrice]
            }
            if !priceMap.isEmpty {
                self.sendJSON("products", priceMap)
            }
        } catch {
            // Keep fallback USD strings in shop.gd until App Store responds
        }
    }

    private func syncEntitlements(requestId: String?) async {
        var owned: [String] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil, Self.productIDs.contains(tx.productID) {
                if !owned.contains(tx.productID) {
                    owned.append(tx.productID)
                }
            }
        }
        if let rid = requestId {
            self.sendJSON("restore", ["requestId": rid, "state": "ok", "owned": owned])
        } else {
            self.sendJSON("owned", owned)
        }
    }

    private func sendJSON(_ kind: String, _ obj: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let str = String(data: data, encoding: .utf8) else { return }
        send(kind, str)
    }

    private func send(_ kind: String, _ payload: String) {
        DispatchQueue.main.async { [weak self] in
            self?.emitEvent?(kind, payload)
        }
    }
}

#if canImport(GoogleMobileAds)
extension CueLabStoreIOS: FullScreenContentDelegate {
    public func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        adLock.lock()
        let kind = pendingAdKind
        adShowing = false
        pendingAdKind = ""
        rewardEarned = false
        adLock.unlock()
        send("ad_finished", "false")
        if kind == "rewarded" { loadRewarded() }
    }

    public func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        adLock.lock()
        let kind = pendingAdKind
        let earned = (kind == "rewarded") ? rewardEarned : true
        adShowing = false
        pendingAdKind = ""
        rewardEarned = false
        adLock.unlock()
        send("ad_finished", earned ? "true" : "false")
        if kind == "rewarded" { loadRewarded() }
    }
}
#endif
