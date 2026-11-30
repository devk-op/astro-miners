import SwiftUI
import UIKit
import WebKit

struct GameView: UIViewRepresentable {
    func makeCoordinator() -> GameBridge { GameBridge() }

    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(bridge, name: "app")
        config.userContentController.addUserScript(
            WKUserScript(source: bridge.bootScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        let bg = UIColor(named: "LaunchBackground")
        web.isOpaque = false
        web.backgroundColor = bg
        web.scrollView.backgroundColor = bg
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.navigationDelegate = bridge
        #if DEBUG
        web.isInspectable = true
        #endif

        if let page = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Native side of the page: saves progress in UserDefaults and plays haptics.
@MainActor
final class GameBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let storeKey = "webStore"
    private var store: [String: String]
    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)
    private let notify = UINotificationFeedbackGenerator()

    override init() {
        store = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String] ?? [:]
        super.init()
    }

    func bootScript() -> String {
        let data = (try? JSONSerialization.data(withJSONObject: store)) ?? Data("{}".utf8)
        return "window.__APP={store:\(String(decoding: data, as: UTF8.self))};"
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["t"] as? String else { return }
        switch type {
        case "set":
            guard let key = body["k"] as? String, key.hasPrefix("astro-miners"),
                  let value = body["v"] as? String, value.utf8.count < 200_000 else { return }
            store[key] = value
            UserDefaults.standard.set(store, forKey: Self.storeKey)
        case "haptic":
            switch body["s"] as? String {
            case "light": impactLight.impactOccurred()
            case "medium": impactMedium.impactOccurred()
            case "success": notify.notificationOccurred(.success)
            case "warning": notify.notificationOccurred(.warning)
            case "error": notify.notificationOccurred(.error)
            default: break
            }
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.isFileURL || url.scheme == "about" { return .allow }
        if navigationAction.navigationType == .linkActivated { await UIApplication.shared.open(url) }
        return .cancel
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
