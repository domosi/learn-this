import Foundation
import WebKit

/// The app's line to Firestore.
///
/// The Firebase site has a page without any interface, `/bridge.html`, that signs in and keeps one live
/// Firestore listener open (firebase/public/app.js). This class loads that page in a web view nobody sees
/// and passes messages both ways: the page pushes the word list whenever it changes, the app asks for
/// actions (add, archive, a recording's address…). Nothing polls, and the app needs no Firebase SDK,
/// so it still builds with plain `swiftc`.
///
/// Used by the Mac panel app and the iOS app (ios/App/Bridge.swift is a link to this file).
@MainActor
final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct State: Equatable {
        var signedIn = false
        var error: String?
        var offline = false
    }
    enum Failure: LocalizedError {
        case notConnected, page(String)
        var errorDescription: String? {
            switch self {
            case .notConnected: return "Not connected yet."
            case .page(let m): return m
            }
        }
    }

    /// JSON arrays of the current words and of the archived ones, on every change.
    var onItems: ((_ items: Data, _ archived: Data) -> Void)?
    var onState: ((State) -> Void)?
    private(set) var state = State() { didSet { if state != oldValue { onState?(state) } } }
    /// The web view, for apps that must keep it inside a window to stay awake (iOS).
    private(set) var webView: WKWebView?

    private var server = ""
    private var token = ""
    private var triedSignIn = false
    private var pending: [Int: CheckedContinuation<String?, Error>] = [:]
    private var nextId = 1
    private var retry: Task<Void, Never>?

    /// Connect to a server (the Firebase site's address) with the shared token. Calling it again with the
    /// same values does nothing; `force` reloads the page.
    func connect(server: String, token: String, force: Bool = false) {
        if !force, webView != nil, server == self.server, token == self.token { return }
        disconnect()
        self.server = server
        self.token = token
        guard !token.isEmpty, let url = URL(string: server + "/bridge.html"), url.scheme != nil else { return }
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(Relay(self), name: "lt")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: cfg)
        web.navigationDelegate = self
        webView = web
        web.load(URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20))
    }

    func disconnect() {
        retry?.cancel(); retry = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "lt")
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView = nil
        triedSignIn = false
        let waiting = pending; pending = [:]
        waiting.values.forEach { $0.resume(throwing: Failure.notConnected) }
        state = State()
    }

    /// Ask the page to do something (see bridge.html for the names). Returns its answer when that is a text.
    @discardableResult
    func call(_ name: String, _ args: [String: Any] = [:]) async throws -> String? {
        guard let web = webView, let json = try? JSONSerialization.data(withJSONObject: args),
              let text = String(data: json, encoding: .utf8) else { throw Failure.notConnected }
        let id = nextId; nextId += 1
        return try await withCheckedThrowingContinuation { c in
            pending[id] = c
            web.evaluateJavaScript("LT.call(\(id), '\(name)', \(text)); null") { [weak self] _, err in
                guard err != nil else { return }                  // the page is not up (yet)
                self?.pending.removeValue(forKey: id)?.resume(throwing: Failure.notConnected)
            }
        }
    }

    // MARK: messages from the page
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = message.body as? String { receive(text) }
    }

    private func receive(_ text: String) {
        guard let data = text.data(using: .utf8),
              let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = m["type"] as? String else { return }
        switch type {
        case "items":
            guard let items = try? JSONSerialization.data(withJSONObject: m["items"] ?? []),
                  let archived = try? JSONSerialization.data(withJSONObject: m["archived"] ?? []) else { return }
            onItems?(items, archived)
        case "state":
            let signedIn = m["signedIn"] as? Bool ?? false
            if !signedIn, !triedSignIn, m["fatal"] == nil {       // first contact: trade the token for a sign-in
                triedSignIn = true
                Task {
                    do { try await self.call("signIn", ["token": self.token]) }
                    catch { self.state = State(error: error.localizedDescription == "unauthorized" ? "Wrong token" : error.localizedDescription) }
                }
                return
            }
            state = State(signedIn: signedIn, error: m["error"] as? String, offline: m["offline"] as? Bool ?? false)
        case "result":
            guard let id = m["id"] as? Int, let c = pending.removeValue(forKey: id) else { return }
            if m["ok"] as? Bool == true { c.resume(returning: m["value"] as? String) }
            else { c.resume(throwing: Failure.page(m["error"] as? String ?? "failed")) }
        default: break
        }
    }

    // MARK: the page itself could not be loaded, or its process went away: load it again
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError error: Error) { loadFailed() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError error: Error) { loadFailed() }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { loadFailed() }
    func webView(_ w: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let code = (response.response as? HTTPURLResponse)?.statusCode ?? 200
        if code >= 400 { state = State(error: "\(server) is not a Learn this Firebase site (it answered \(code))") }
        return code >= 400 ? .cancel : .allow
    }

    private func loadFailed() {
        let (server, token) = (self.server, self.token)
        if state.error == nil { state = State(error: "Cannot reach \(server)") }
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.connect(server: server, token: token, force: true)
        }
    }
}

/// WKUserContentController keeps its message handler alive; this keeps that from pinning the Bridge.
@MainActor
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var target: Bridge?
    init(_ target: Bridge) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}
