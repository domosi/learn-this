import SwiftUI
import WebKit

/// The word list, kept current by Firestore. Nothing is fetched on a timer: the bridge page holds one
/// live listener and pushes every change here (see Bridge.swift).
@MainActor
final class Feed: ObservableObject {
    static let shared = Feed()
    @Published var words: [Word] = []
    @Published var status: String?
    @Published var signedIn = false
    /// The bridge's web view; iOS keeps a page running only while its view is inside a window.
    @Published var web: WKWebView?
    private let bridge = Bridge()

    private init() {
        bridge.onItems = { [weak self] items, _ in
            if let list = try? JSONDecoder().decode([Word].self, from: items) { self?.words = list }
        }
        bridge.onState = { [weak self] s in
            self?.signedIn = s.signedIn
            self?.status = s.error ?? (s.offline && s.signedIn ? "Offline: showing the saved copy." : nil)
        }
    }

    /// Connect with the saved settings; calling it again with unchanged settings does nothing.
    func connect(force: Bool = false) {
        guard Settings.isConfigured else { return }
        bridge.connect(server: Settings.server, token: Settings.token, force: force)
        web = bridge.webView
    }

    /// For the Test button: wait for the sign-in to finish and say how it went.
    func check() async -> String {
        connect(force: true)
        for _ in 0..<40 where !signedIn && bridge.state.error == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        if let e = bridge.state.error { return e == "Wrong token" ? "The server refused the token." : e }
        guard signedIn else { return "The sign-in did not finish. Check the address." }
        try? await Task.sleep(nanoseconds: 700_000_000)
        return "Connected. \(words.count) words."
    }
}

/// Holds the bridge's web view in the window, out of sight.
struct BridgeHolder: UIViewRepresentable {
    let web: WKWebView?
    func makeUIView(context: Context) -> UIView { UIView(frame: .zero) }
    func updateUIView(_ view: UIView, context: Context) {
        guard view.subviews.first !== web else { return }
        view.subviews.forEach { $0.removeFromSuperview() }
        if let web { web.isHidden = true; view.addSubview(web) }
    }
}
