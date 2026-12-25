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
    private static let maxAutoRetries = 2

    private var products: [String: Product] = [:]
    private var updatesTask: Task<Void, Never>?
    private var emitEvent: ((String, String) -> Void)?
    private var interstitialUnitID = ""
    private var rewardedUnitID = ""
    private let adLock = NSLock()
    private var lifecycleRegistered = false
    private var inBackground = false
    private var adsStarted = false
    private var adsReady = false
    private var pendingInterstitialPreload = false
    private var pendingRewardedPreload = false
    private var adShowing = false
    private var pendingAdKind = ""
    private var rewardEarned = false
    // the number of the last ad showAd started, and whether that attempt has ended (one end per attempt)
    private var adSeq = 0
    private var adEnded = true

    #if canImport(GoogleMobileAds)
    private var interstitialAd: InterstitialAd?
    private var rewardedAd: RewardedAd?
    private var interstitialAt: CFTimeInterval = 0
    private var rewardedAt: CFTimeInterval = 0
    private var interstitialRetry = 0
    private var rewardedRetry = 0
    private var interstitialRetryGen: UInt64 = 0
    private var rewardedRetryGen: UInt64 = 0
    private var interstitialRetryWork: DispatchWorkItem?
    private var rewardedRetryWork: DispatchWorkItem?
    private var loadingInterstitial = false
    private var loadingRewarded = false
    #endif

    @objc public func configure(emitter: @escaping (String, String) -> Void) {
        self.emitEvent = emitter
    }

    @objc public func start(interstitialId: String, rewardedId: String) {
        let rawTestFlag = Bundle.main.object(forInfoDictionaryKey: "CueLabUseTestAds")
        let forceTestAds = (rawTestFlag as? Bool) == true
            || (rawTestFlag as? NSNumber)?.boolValue == true
            || (rawTestFlag as? String)?.lowercased() == "true"
        adLock.lock()
        self.interstitialUnitID = forceTestAds ? Self.testInterstitialUnitID : interstitialId
        self.rewardedUnitID = forceTestAds ? Self.testRewardedUnitID : rewardedId
        adLock.unlock()
        registerLifecycleObserversIfNeeded()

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
            if !self.adsReady || self.inBackground {
                if kind == "interstitial" { self.pendingInterstitialPreload = true }
                else if kind == "rewarded" { self.pendingRewardedPreload = true }
                self.adLock.unlock()
                return
            }
            if kind == "interstitial" {
                if self.isStale(self.interstitialAt) { self.interstitialAd = nil }
                let need = (self.interstitialAd == nil && !self.loadingInterstitial)
                if need {
                    self.interstitialRetryGen &+= 1
                    self.interstitialRetryWork?.cancel()
                    self.interstitialRetryWork = nil
                    self.interstitialRetry = 0
                }
                self.adLock.unlock()
                if need { self.loadInterstitial() }
            } else if kind == "rewarded" {
                if self.isStale(self.rewardedAt) { self.rewardedAd = nil }
                let need = (self.rewardedAd == nil && !self.loadingRewarded)
                if need {
                    self.rewardedRetryGen &+= 1
                    self.rewardedRetryWork?.cancel()
                    self.rewardedRetryWork = nil
                    self.rewardedRetry = 0
                }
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
                if !adsReady || inBackground {
                    pendingInterstitialPreload = true
                    adLock.unlock()
                    return false
                }
                let shouldLoad = !loadingInterstitial
                if shouldLoad {
                    interstitialRetryGen &+= 1
                    interstitialRetryWork?.cancel()
                    interstitialRetryWork = nil
                    interstitialRetry = 0
                }
                adLock.unlock()
                if shouldLoad {
                    DispatchQueue.main.async { [weak self] in self?.loadInterstitial() }
                }
                return false
            }
            adShowing = true
            interstitialAd = nil
            pendingAdKind = "interstitial"
            rewardEarned = false
            adSeq &+= 1
            adEnded = false
            let seq = adSeq
            adLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self, let vc = self.topViewController() else {
                    self?.endAd(seq, failed: true)
                    return
                }
                ad.fullScreenContentDelegate = self
                ad.present(from: vc)
            }
            return true
        } else if kind == "rewarded" {
            guard let ad = rewardedAd, !isStale(rewardedAt) else {
                rewardedAd = nil
                if !adsReady || inBackground {
                    pendingRewardedPreload = true
                    adLock.unlock()
                    return false
                }
                let shouldLoad = !loadingRewarded
                if shouldLoad {
                    rewardedRetryGen &+= 1
                    rewardedRetryWork?.cancel()
                    rewardedRetryWork = nil
                    rewardedRetry = 0
                }
                adLock.unlock()
                if shouldLoad {
                    DispatchQueue.main.async { [weak self] in self?.loadRewarded() }
                }
                return false
            }
            adShowing = true
            rewardedAd = nil
            pendingAdKind = "rewarded"
            rewardEarned = false
            adSeq &+= 1
            adEnded = false
            let seq = adSeq
            adLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self, let vc = self.topViewController() else {
                    self?.endAd(seq, failed: true)
                    return
                }
                ad.fullScreenContentDelegate = self
                ad.present(from: vc) { [weak self] in
                    guard let self else { return }
                    self.adLock.lock()
                    // told when earned, apart from the close, so a lost close cannot lose the reward
                    // told once even after the close (either order); the game pays a settled attempt's late reward once
                    // only this attempt's flag: a late handler from an older ad never marks the next one earned (F62-1)
                    let first = !self.rewardEarned && self.adSeq == seq
                    if self.adSeq == seq { self.rewardEarned = true }
                    self.adLock.unlock()
                    if first { self.send("ad_earned", self.adJSON("rewarded", seq, "earned")) }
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

    /// The number of the last ad showAd started (the game keeps it with its request).
    @objc public func currentAdSeq() -> Int {
        adLock.lock()
        defer { adLock.unlock() }
        return adSeq
    }

    /// True while an ad of ours is opening or on screen.
    @objc public func adBusy() -> Bool {
        adLock.lock()
        defer { adLock.unlock() }
        return adShowing
    }

    private func adJSON(_ kind: String, _ seq: Int, _ result: String) -> String {
        return "{\"kind\":\"\(kind == "rewarded" ? "rewarded" : "interstitial")\",\"seq\":\(seq),\"result\":\"\(result)\"}"
    }

    /// The one end of attempt seq: "earned" when its reward came, else "failed" or "closed"; a second end is dropped.
    /// Returns the kind that ended ("" when it had already ended).
    @discardableResult
    private func endAd(_ seq: Int, failed: Bool) -> String {
        adLock.lock()
        guard seq == adSeq, !adEnded else {
            adLock.unlock()
            return ""
        }
        adEnded = true
        let kind = pendingAdKind
        let earned = kind == "rewarded" && rewardEarned
        adShowing = false
        pendingAdKind = ""
        rewardEarned = false
        adLock.unlock()
        send("ad_finished", adJSON(kind, seq, earned ? "earned" : (failed ? "failed" : "closed")))
        return kind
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
            let bg = self.inBackground
            var needI = false
            var needR = false
            if !bg {
                needI = self.pendingInterstitialPreload
                needR = self.pendingRewardedPreload
                self.pendingInterstitialPreload = false
                self.pendingRewardedPreload = false
            }
            self.adLock.unlock()
            if needI || needR {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if needI { self.loadInterstitial() }
                    if needR { self.loadRewarded() }
                }
            }
        }
        #endif
    }

    private func registerLifecycleObserversIfNeeded() {
        adLock.lock()
        guard !lifecycleRegistered else {
            adLock.unlock()
            return
        }
        lifecycleRegistered = true
        adLock.unlock()
        let syncInitialState = { [weak self] in
            guard let self else { return }
            let bg = (UIApplication.shared.applicationState == .background)
            self.adLock.lock()
            self.inBackground = bg
            self.adLock.unlock()
        }
        if Thread.isMainThread {
            syncInitialState()
        } else {
            DispatchQueue.main.async(execute: syncInitialState)
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.adLock.lock()
            self.inBackground = true
            #if canImport(GoogleMobileAds)
            // a retry that was waiting is cancelled below: reload on return to the foreground instead
            if self.interstitialRetryWork != nil { self.pendingInterstitialPreload = true }
            if self.rewardedRetryWork != nil { self.pendingRewardedPreload = true }
            self.interstitialRetryGen &+= 1
            self.interstitialRetryWork?.cancel()
            self.interstitialRetryWork = nil
            self.rewardedRetryGen &+= 1
            self.rewardedRetryWork?.cancel()
            self.rewardedRetryWork = nil
            #endif
            self.adLock.unlock()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.adLock.lock()
            self.inBackground = false
            #if canImport(GoogleMobileAds)
            var needI = false
            var needR = false
            if self.adsReady {
                if self.pendingInterstitialPreload {
                    self.pendingInterstitialPreload = false
                    if self.interstitialAd == nil && !self.loadingInterstitial {
                        self.interstitialRetryGen &+= 1
                        self.interstitialRetryWork?.cancel()
                        self.interstitialRetryWork = nil
                        self.interstitialRetry = 0
                        needI = true
                    }
                }
                if self.pendingRewardedPreload {
                    self.pendingRewardedPreload = false
                    if self.rewardedAd == nil && !self.loadingRewarded {
                        self.rewardedRetryGen &+= 1
                        self.rewardedRetryWork?.cancel()
                        self.rewardedRetryWork = nil
                        self.rewardedRetry = 0
                        needR = true
                    }
                }
            }
            self.adLock.unlock()
            if needI { self.loadInterstitial() }
            if needR { self.loadRewarded() }
            #else
            self.adLock.unlock()
            #endif
        }
    }

    #if canImport(GoogleMobileAds)
    private func loadInterstitial() {
        adLock.lock()
        guard adsReady, !inBackground, !interstitialUnitID.isEmpty, !loadingInterstitial, interstitialAd == nil else {
            adLock.unlock()
            return
        }
        interstitialRetryGen &+= 1
        interstitialRetryWork?.cancel()
        interstitialRetryWork = nil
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
                self.interstitialRetryGen &+= 1
                self.interstitialRetryWork?.cancel()
                self.interstitialRetryWork = nil
                ad.fullScreenContentDelegate = self
                self.adLock.unlock()
            } else {
                self.interstitialAd = nil
                guard !self.inBackground, self.interstitialRetry < Self.maxAutoRetries else {
                    // the failure arrived in the background: reload on return to the foreground
                    if self.inBackground && self.interstitialRetry < Self.maxAutoRetries { self.pendingInterstitialPreload = true }
                    self.adLock.unlock()
                    return
                }
                let delay: TimeInterval = self.interstitialRetry == 0 ? 30.0 : 120.0
                self.interstitialRetry += 1
                self.interstitialRetryGen &+= 1
                let gen = self.interstitialRetryGen
                self.interstitialRetryWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.adLock.lock()
                    guard self.interstitialRetryGen == gen, !self.inBackground else {
                        self.adLock.unlock()
                        return
                    }
                    self.interstitialRetryWork = nil
                    self.adLock.unlock()
                    self.loadInterstitial()
                }
                self.interstitialRetryWork = work
                self.adLock.unlock()
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        }
    }

    private func loadRewarded() {
        adLock.lock()
        guard adsReady, !inBackground, !rewardedUnitID.isEmpty, !loadingRewarded, rewardedAd == nil else {
            adLock.unlock()
            return
        }
        rewardedRetryGen &+= 1
        rewardedRetryWork?.cancel()
        rewardedRetryWork = nil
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
                self.rewardedRetryGen &+= 1
                self.rewardedRetryWork?.cancel()
                self.rewardedRetryWork = nil
                ad.fullScreenContentDelegate = self
                self.adLock.unlock()
            } else {
                self.rewardedAd = nil
                guard !self.inBackground, self.rewardedRetry < Self.maxAutoRetries else {
                    // the failure arrived in the background: reload on return to the foreground
                    if self.inBackground && self.rewardedRetry < Self.maxAutoRetries { self.pendingRewardedPreload = true }
                    self.adLock.unlock()
                    return
                }
                let delay: TimeInterval = self.rewardedRetry == 0 ? 30.0 : 120.0
                self.rewardedRetry += 1
                self.rewardedRetryGen &+= 1
                let gen = self.rewardedRetryGen
                self.rewardedRetryWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.adLock.lock()
                    guard self.rewardedRetryGen == gen, !self.inBackground else {
                        self.adLock.unlock()
                        return
                    }
                    self.rewardedRetryWork = nil
                    self.adLock.unlock()
                    self.loadRewarded()
                }
                self.rewardedRetryWork = work
                self.adLock.unlock()
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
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
    public func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        adLock.lock()
        let seq = adSeq
        let kind = pendingAdKind
        let live = !adEnded && kind != ""
        adLock.unlock()
        if live { send("ad_shown", adJSON(kind, seq, "shown")) }
    }

    public func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        adLock.lock()
        let seq = adSeq
        adLock.unlock()
        if endAd(seq, failed: true) == "rewarded" { reloadRewardedAfterAd() }
    }

    public func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        adLock.lock()
        let seq = adSeq
        adLock.unlock()
        if endAd(seq, failed: false) == "rewarded" { reloadRewardedAfterAd() }
    }

    private func reloadRewardedAfterAd() {
        adLock.lock()
        var shouldLoadRewarded = false
        rewardedRetry = 0
        rewardedRetryGen &+= 1
        rewardedRetryWork?.cancel()
        rewardedRetryWork = nil
        if !adsReady || inBackground {
            pendingRewardedPreload = true
        } else {
            shouldLoadRewarded = true
        }
        adLock.unlock()
        if shouldLoadRewarded { loadRewarded() }
    }
}
#endif
