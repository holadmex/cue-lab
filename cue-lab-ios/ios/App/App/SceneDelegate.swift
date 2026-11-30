import UIKit
import WebKit
import Capacitor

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
        SceneDelegateProxy.shared.scene(scene, openURLContexts: contexts)
    }
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}

class CueLabViewController: CAPBridgeViewController {
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override func capacitorDidLoad() {
        super.capacitorDidLoad()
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
