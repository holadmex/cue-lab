import UIKit
import WebKit
import Capacitor
import JavaScriptCore

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = CueLabViewController()
        window?.makeKeyAndVisible()
        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }
    func sceneWillResignActive(_ scene: UIScene) { setHidden(true) }
    func sceneDidBecomeActive(_ scene: UIScene) { setHidden(false) }
    private func setHidden(_ hidden: Bool) {
        (window?.rootViewController as? CAPBridgeViewController)?.webView?.evaluateJavaScript("window.cueLabHidden && window.cueLabHidden(\(hidden ? "true" : "false"))", completionHandler: nil)
    }
    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { deliverJoin(url) }
        SceneDelegateProxy.shared.scene(scene, openURLContexts: contexts)
    }
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        if let url = userActivity.webpageURL { deliverJoin(url) }
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
    private func deliverJoin(_ url: URL) {
        guard url.scheme == "https", url.host == "cuelab.holadmex.online", url.path.hasPrefix("/j/") else { return }
        let code = String(url.path.dropFirst(3)).uppercased()
        guard code.range(of: "^[A-HJ-NP-Z2-9]{8}$", options: .regularExpression) != nil else { return }
        (window?.rootViewController as? CAPBridgeViewController)?.webView?.evaluateJavaScript("window.cueLabJoin && window.cueLabJoin('\(code)')", completionHandler: nil)
    }
}

class CueLabViewController: CAPBridgeViewController {
    override var prefersStatusBarHidden: Bool { true }
    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        webView!.configuration.userContentController.add(PlannerBridge(owner: self), name: "planner")
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-CueLabSmoke") {
            let content = webView!.configuration.userContentController
            content.add(PreviewReporter(owner: self), name: "preview")
            let seed = "localStorage.setItem('cue-lab-profile',JSON.stringify({name:'iPhone Preview',avatar:'p0'}));localStorage.setItem('cue-lab-cloth','baize');"
            content.addUserScript(WKUserScript(source: seed, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            if let url = Bundle.main.url(forResource: "ios-smoke", withExtension: "js", subdirectory: "public"), let script = try? String(contentsOf: url, encoding: .utf8) {
                content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            }
        }
        #endif
    }
}

#if DEBUG
private class PreviewReporter: NSObject, WKScriptMessageHandler {
    weak var owner: CueLabViewController?
    init(owner: CueLabViewController) { self.owner = owner }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String,
              ["home", "practice", "spin", "bank", "complete", "failed"].contains(name),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        if let data = try? JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: folder.appendingPathComponent(name + ".json"))
        }
        owner?.webView?.takeSnapshot(with: nil) { image, error in
            if let data = image?.pngData() { try? data.write(to: folder.appendingPathComponent(name + ".png")) }
        }
    }
}
#endif

// Run the shared planner off the UI thread without custom-scheme Web Workers.
private class PlannerBridge: NSObject, WKScriptMessageHandler {
    weak var owner: CueLabViewController?
    private var active = Set<Int>()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.holadmex.cuelab.planner", qos: .userInitiated, attributes: .concurrent)
    private lazy var source: String? = {
        guard let url = Bundle.main.url(forResource: "planner-native", withExtension: "js", subdirectory: "public") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()
    init(owner: CueLabViewController) { self.owner = owner }
    private func isActive(_ id: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return active.contains(id) }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host == "localhost",
              let body = message.body as? [String: Any], let id = body["id"] as? Int else { return }
        if body["terminate"] as? Bool == true { lock.lock(); active.remove(id); lock.unlock(); return }
        guard let data = body["data"], JSONSerialization.isValidJSONObject(data),
              let encoded = try? JSONSerialization.data(withJSONObject: data),
              let payload = String(data: encoded, encoding: .utf8),
              let source = self.source else { return }
        lock.lock(); active.insert(id); lock.unlock()
        queue.async { [weak self] in
            guard let self = self, self.isActive(id), let context = JSContext() else { return }
            let send: @convention(block) (String) -> Void = { [weak self] json in
                guard let self = self, self.isActive(id) else { return }
                DispatchQueue.main.async {
                    guard self.isActive(id) else { return }
                    self.owner?.webView?.evaluateJavaScript("window.cueLabPlannerResult(\(id),\(json))", completionHandler: nil)
                }
            }
            context.setObject(send, forKeyedSubscript: "nativeSend" as NSString)
            context.setObject(payload, forKeyedSubscript: "__payload" as NSString)
            context.exceptionHandler = { _, _ in send("{\"error\":\"Shot planner failed\"}") }
            context.evaluateScript("var self = this; self.postMessage = function(data) { nativeSend(JSON.stringify(data)); };")
            context.evaluateScript(source)
            context.evaluateScript("self.onmessage({data: JSON.parse(__payload)});")
        }
    }
}
