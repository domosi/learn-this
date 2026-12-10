import Foundation
import UIKit

/// Server address and token, shared by the app, the share button and the Safari button (App Group).
enum Settings {
    /// "group.<BUNDLE_PREFIX>": the prefix comes from Config/Base.xcconfig or your Local.xcconfig.
    static let group = Bundle.main.object(forInfoDictionaryKey: "LearnThisAppGroup") as? String ?? "group.dev.domosi.learnthis"
    static var store: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    /// For trying the app against another server (the Firebase emulator) without changing the saved settings:
    /// xcrun simctl launch booted dev.domosi.learnthis.ios with SIMCTL_CHILD_LEARNTHIS_SERVER and …_TOKEN set.
    private static let env = ProcessInfo.processInfo.environment

    static var server: String {
        get { env["LEARNTHIS_SERVER"] ?? store.string(forKey: "server") ?? "" }
        set { store.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression), forKey: "server") }
    }
    static var token: String {
        get { env["LEARNTHIS_TOKEN"] ?? store.string(forKey: "token") ?? "" }
        set { store.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "token") }
    }
    static var isConfigured: Bool { !token.isEmpty && URL(string: server)?.scheme != nil }
}

struct Word: Codable, Identifiable {
    struct Enrichment: Codable { var translation: String?; var explanation: String? }
    let id: String
    var text: String
    var enrichment: Enrichment?
    var enrichment_status: String?
}

enum ApiError: LocalizedError {
    case notSetUp, server(Int), unreachable
    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Open Learn this and enter your server first."
        case .server(401): return "The server refused the token."
        case .server(let code): return "The server answered \(code)."
        case .unreachable: return "Couldn't reach the server."
        }
    }
}

/// Adding a word from the app, the share button, the Safari button or a shortcut: one request to the
/// server's /ingest. Reading the words is not done here; the app gets them live from Firestore (Feed.swift).
enum Api {
    private static func request(_ path: String, method: String = "GET") throws -> URLRequest {
        guard Settings.isConfigured, let url = URL(string: Settings.server + path) else { throw ApiError.notSetUp }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 10
        r.setValue("Bearer \(Settings.token)", forHTTPHeaderField: "Authorization")
        return r
    }

    private static func send(_ r: URLRequest) async throws -> Data {
        guard let (data, resp) = try? await URLSession.shared.data(for: r), let http = resp as? HTTPURLResponse else { throw ApiError.unreachable }
        guard (200..<300).contains(http.statusCode) else { throw ApiError.server(http.statusCode) }
        return data
    }

    /// Store a word or phrase. Everything but `text` is optional.
    static func add(_ text: String, context: String? = nil, source: String, url: String? = nil, title: String? = nil) async throws {
        var r = try request("/ingest", method: "POST")
        let pad = await MainActor.run { UIDevice.current.userInterfaceIdiom == .pad }
        var body: [String: String] = [
            "text": text, "source_app": source, "lang": "en",
            "device": pad ? "ipad" : "iphone",
            "captured_at": ISO8601DateFormatter().string(from: Date()),
        ]
        if let context, !context.isEmpty { body["context"] = context }
        if let url, !url.isEmpty { body["source_url"] = url }
        if let title, !title.isEmpty { body["source_title"] = title }
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await send(r)
    }

    /// One line, single spaces; nil when nothing is left.
    static func clean(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return t.isEmpty ? nil : t
    }
}
