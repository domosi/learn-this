import Foundation
import AVFoundation
import SwiftUI

struct Enrichment: Codable {
    var lemma: String?
    var part_of_speech: String?
    var translation: String?
    var explanation: String?
    var examples: [String]?
    var pronunciation: String?
    var notes: String?
    var provider: String?
    var enriched_at: String?
}

/// The longer explanation the server adds after the quick translation.
struct Deep: Codable {
    struct OtherMeaning: Codable, Hashable { var meaning: String; var example: String }
    struct Example: Codable, Hashable { var sentence: String; var explanation: String; var translation: String? }
    struct Line: Codable, Hashable { var speaker: String; var text: String }
    struct Similar: Codable, Hashable { var word: String; var difference: String }
    var meaning: String?
    var other_meanings: [OtherMeaning]?
    var examples: [Example]?
    var dialogue: [Line]?
    var collocations: [String]?
    var similar_words: [Similar]?
    var common_mistakes: String?
    var provider: String?
    var made_at: String?
}

struct Item: Codable, Identifiable, Equatable {
    static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.version == b.version }
    let id: String
    var received_at: String
    var captured_at: String?
    var text: String
    var context: String?
    var source_url: String?
    var source_title: String?
    var source_app: String?
    var device: String?
    var enrichment: Enrichment?
    var enrichment_status: String
    var enrichment_error: String?
    var deep: Deep?
    var deep_status: String?
    var deep_error: String?
    /// Background work still waiting: kind ("translate", "deep", "audio:word"...) -> when.
    var jobs: [String: Job]?
    /// Recordings already made on the server.
    var audio_ready: [String]?
    /// Set only on archived words: when it was archived and when the server removes it for good.
    var archived_at: String?
    var purge_at: String?

    /// "Deleted in 12 days" for an archived word.
    var purgeText: String {
        guard let p = purge_at, let d = ISO8601DateFormatter.flexible(p) else { return "" }
        let days = Int((d.timeIntervalSinceNow / 86400).rounded(.up))
        return days <= 1 ? "Deleted within a day" : "Deleted in \(days) days"
    }

    struct Job: Codable { var due_at: String; var attempts: Int }

    /// "18:40" for a waiting job of this kind, if any.
    func nextTry(_ kind: String) -> String? {
        guard let j = jobs?[kind], let d = ISO8601DateFormatter.flexible(j.due_at) else { return nil }
        return d.formatted(date: .omitted, time: .shortened)
    }
    var recordingsWaiting: Int { (jobs ?? [:]).keys.filter { $0.hasPrefix("audio:") }.count }

    /// Changes whenever the translation or the deep section is (re)made: drives UI refresh and audio caching.
    var version: String {
        [enrichment_status, enrichment?.enriched_at ?? "", deep_status ?? "", deep?.made_at ?? "",
         (audio_ready ?? []).joined(separator: ","), (jobs ?? [:]).keys.sorted().joined(separator: ",")].joined(separator: "|")
    }

    var receivedDate: Date? { ISO8601DateFormatter.flexible(received_at) }
}

/// Server address + token shared by every Apple client (Mac panel, Mac Quick Actions,
/// the Shortcut on Mac/iPad/iPhone). Lives in iCloud Drive > Shortcuts > learn-this.json
/// so changing the server is one edit, synced everywhere.
struct SharedConfig: Codable {
    var server: String
    var token: String

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/learn-this.json")
    }
    static func load() -> SharedConfig? {
        guard let d = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SharedConfig.self, from: d)
    }
    func save() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let d = try? enc.encode(self) else { return }
        try? FileManager.default.createDirectory(at: SharedConfig.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: SharedConfig.fileURL, options: .atomic)
    }
}

struct Config: Codable, Equatable {
    var serverUrl: String = "http://localhost:8787"
    var token: String = ""

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearnThis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }
    /// Local file holds this Mac's preferences; the shared iCloud file, when present, wins for server + token.
    static func load() -> Config {
        var c = Config()
        if let d = try? Data(contentsOf: fileURL), let local = try? JSONDecoder().decode(Config.self, from: d) { c = local }
        if let shared = SharedConfig.load(), !shared.server.isEmpty {
            c.serverUrl = shared.server
            c.token = shared.token
        }
        // for trying the app against another server (the Firebase emulator) without touching the settings
        let env = ProcessInfo.processInfo.environment
        if let s = env["LEARNTHIS_SERVER"], let t = env["LEARNTHIS_TOKEN"] { c.serverUrl = s; c.token = t }
        return c
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { try? d.write(to: Config.fileURL) }
        SharedConfig(server: serverUrl, token: token).save()
    }
    var isConfigured: Bool { !token.isEmpty && URL(string: serverUrl) != nil }
}

extension ISO8601DateFormatter {
    static let withFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    static let plain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    static func flexible(_ s: String) -> Date? { withFrac.date(from: s) ?? plain.date(from: s) }
}

/// Plays one recording at a time and lets the caller await its end.
@MainActor
final class AudioPlayback: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var finished: CheckedContinuation<Void, Never>?

    func play(_ data: Data) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            // recordings are AAC (.m4a); older ones may still be WAV, which the player recognises by itself
            guard let p = (try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.m4a.rawValue))
                    ?? (try? AVAudioPlayer(data: data)) else { c.resume(); return }
            p.delegate = self
            player = p
            finished = c
            if !p.play() { done() }
        }
    }
    func stop() { player?.stop(); done() }
    private func done() {
        let c = finished
        finished = nil
        player = nil
        c?.resume()
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.done() }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var items: [Item] = []
    @Published var newIds: Set<String> = []
    @Published var error: String?
    @Published var config: Config = Config.load()
    @Published var lastRefresh: Date?
    @Published var health: String?
    @Published var showSettings = false
    @Published var fullScreen = false
    @Published var newWord = ""
    @Published var addStatus: String?
    /// Set by the AppDelegate: resizes the window between side panel and full screen.
    var onToggleFullScreen: (() -> Void)?
    /// The card just archived: the footer offers Undo for a few seconds.
    @Published var pendingDelete: Item?
    private var pendingDeleteIndex = 0
    private var deleteTask: Task<Void, Never>?
    private var archiveCall: Task<Void, Never>?
    /// Archived words (the server removes each 30 days after it was archived) and the screen that lists them.
    @Published var archived: [Item] = []
    @Published var showArchive = false
    /// Archived word waiting for a yes/no on "delete for good".
    @Published var confirmDelete: String?
    // view state lives here because @State needs Xcode's SwiftUI macro plugin, absent from the CLT toolchain
    @Published var query = ""
    @Published var expanded: Set<String> = []
    @Published var draftUrl = ""
    @Published var draftToken = ""
    @Published var settingsStatus = ""
    @Published var launchAtLogin = false

    /// The live line to Firestore; it pushes the list here whenever a word changes.
    private let bridge = Bridge()
    private var configWatch: DispatchSourceFileSystemObject?
    private var seenIds: Set<String> = []
    private var firstLoad = true
    private let synth = AVSpeechSynthesizer()
    /// "itemId/part" currently playing or being fetched, for the play buttons' state.
    @Published var nowPlaying: String?
    @Published var loadingAudio: String?
    private let audio = AudioPlayback()
    private var playTask: Task<Void, Never>?
    private var audioCache: [String: Data] = [:]

    init() {
        showSettings = !config.isConfigured
        bridge.onItems = { [weak self] items, archived in self?.received(items, archived) }
        bridge.onState = { [weak self] state in
            guard let self else { return }
            if let e = state.error { self.error = e } else if state.signedIn { self.error = nil }
        }
        connect()
        watchSharedConfig()
    }

    /// (Re)connect with the current settings. The words then arrive by themselves.
    func connect(force: Bool = false) {
        guard config.isConfigured else { return }
        bridge.connect(server: config.serverUrl, token: config.token, force: force)
    }

    /// The refresh button: the list is always live, so this only rebuilds the connection.
    func refresh() async {
        reloadConfig()
        connect(force: true)
    }

    /// Follow the shared file in iCloud Drive: `set-server.sh` on any Mac moves this app to the new server.
    private func watchSharedConfig() {
        let fd = open(SharedConfig.fileURL.deletingLastPathComponent().path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { [weak self] in Task { @MainActor in self?.reloadConfig() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        configWatch = src
    }

    private func reloadConfig() {
        let latest = Config.load()
        guard latest != config else { return }
        config = latest; items = []; archived = []; seenIds = []; firstLoad = true
        connect()
    }

    private func received(_ itemsData: Data, _ archivedData: Data) {
        guard var fetched = try? JSONDecoder().decode([Item].self, from: itemsData) else { return }
        if let p = pendingDelete { fetched.removeAll { $0.id == p.id } }
        let ids = Set(fetched.map { $0.id })
        if !firstLoad {
            let fresh = ids.subtracting(seenIds)
            if !fresh.isEmpty { newIds.formUnion(fresh) }
        }
        seenIds = ids
        firstLoad = false
        if fetched != items { items = fetched }
        if let list = try? JSONDecoder().decode([Item].self, from: archivedData),
           list.map(\.id) != archived.map(\.id) || list.map(\.purge_at) != archived.map(\.purge_at) { archived = list }
        lastRefresh = Date()
    }

    func markSeen(_ id: String) { newIds.remove(id) }
    func markAllSeen() { newIds.removeAll() }

    func retry(_ item: Item) async {
        _ = try? await bridge.call("retry", ["id": item.id])
    }

    func toggleFullScreen() { onToggleFullScreen?() }

    /// Add a word typed by hand. "word | sentence" also stores the sentence as its context.
    func addManualWord() async {
        let raw = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let parts = raw.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        var body: [String: String] = ["text": parts[0], "source_app": "manual", "device": "mac", "lang": "en"]
        if parts.count > 1, !parts[1].isEmpty { body["context"] = parts[1] }
        do {
            try await bridge.call("add", body)
            newWord = ""
            addStatus = nil
        } catch {
            addStatus = "Could not add: \(error.localizedDescription)"
        }
    }

    /// Store text captured from another app (menu bar button). Returns whether it was taken.
    func capture(_ text: String, sourceApp: String) async -> Bool {
        guard config.isConfigured else { return false }
        let body = ["text": text, "source_app": sourceApp, "device": "mac", "lang": "en",
                    "captured_at": ISO8601DateFormatter.plain.string(from: Date())]
        return (try? await bridge.call("add", body)) != nil
    }

    /// Archive: the card leaves the list now and stays restorable for 30 days.
    /// The footer offers Undo for a few seconds; after that it can be restored from the archive screen.
    func archive(_ item: Item) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        deleteTask?.cancel()
        pendingDeleteIndex = idx
        pendingDelete = item
        newIds.remove(item.id)
        withAnimation(.easeOut(duration: 0.15)) { _ = items.remove(at: idx) }
        let call = Task { [weak self] in
            _ = try? await self?.bridge.call("archive", ["id": item.id])
        }
        archiveCall = call
        deleteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.pendingDelete = nil
        }
    }

    func undoArchive() {
        deleteTask?.cancel(); deleteTask = nil
        guard let item = pendingDelete else { return }
        pendingDelete = nil
        withAnimation(.easeOut(duration: 0.15)) { items.insert(item, at: min(pendingDeleteIndex, items.count)) }
        let call = archiveCall
        Task {
            await call?.value                      // the archive request must land before its undo
            await restore(item)
        }
    }

    func restore(_ item: Item) async {
        _ = try? await bridge.call("restore", ["id": item.id])
        archived.removeAll { $0.id == item.id }
    }

    /// Remove an archived word for good, without waiting for the 30 days.
    func deleteForever(_ item: Item) async {
        _ = try? await bridge.call("remove", ["id": item.id])
        confirmDelete = nil
        archived.removeAll { $0.id == item.id }
    }

    func testConnection() async -> String {
        guard let url = URL(string: config.serverUrl + "/health") else { return "Invalid URL" }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard obj?["backend"] as? String == "firebase" else { return "That address is not a Learn this Firebase site" }
            let enrich = obj?["enrich"] as? String ?? "?"
            let lang = obj?["target_lang"] as? String ?? "?"
            connect(force: true)
            for _ in 0..<40 where !bridge.state.signedIn && bridge.state.error == nil {      // up to 10 s for the sign-in
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            if let e = bridge.state.error { return e == "Wrong token" ? "Server OK, but the token is wrong" : e }
            guard bridge.state.signedIn else { return "Server OK, but the sign-in did not finish" }
            return "OK · enrichment: \(enrich) · \(lang)"
        } catch {
            return "Cannot reach server"
        }
    }

    // MARK: audio
    static let partNames = ["word": "Word", "explanation": "Explanation", "examples": "Examples", "dialogue": "Conversation", "notes": "Notes"]

    func availableParts(_ item: Item) -> [String] {
        var parts = ["word"]
        if item.deep?.meaning != nil || !(item.enrichment?.explanation ?? "").isEmpty { parts.append("explanation") }
        if !(item.deep?.examples ?? []).isEmpty || !(item.enrichment?.examples ?? []).isEmpty { parts.append("examples") }
        if !(item.deep?.dialogue ?? []).isEmpty { parts.append("dialogue") }
        if let d = item.deep, !(d.collocations ?? []).isEmpty || !(d.similar_words ?? []).isEmpty
            || !(d.common_mistakes ?? "").isEmpty { parts.append("notes") }
        return parts
    }

    func isActive(_ item: Item, _ part: String? = nil) -> Bool {
        let key = nowPlaying ?? loadingAudio
        guard let key else { return false }
        return part == nil ? key.hasPrefix(item.id + "/") : key == "\(item.id)/\(part!)"
    }

    /// Play parts of a card in order with the server's voices; the next part downloads while one plays.
    func play(_ item: Item, parts: [String]) {
        stopAudio()
        playTask = Task { [weak self] in
            guard let self else { return }
            var next: Task<Data?, Never>? = Task { await self.fetchAudio(item, parts[0]) }
            for (n, part) in parts.enumerated() {
                let key = "\(item.id)/\(part)"
                self.loadingAudio = key
                let data = await next?.value
                next = n + 1 < parts.count ? Task { await self.fetchAudio(item, parts[n + 1]) } : nil
                if Task.isCancelled { break }
                self.loadingAudio = nil
                if let data {
                    self.nowPlaying = key
                    await self.audio.play(data)
                    self.nowPlaying = nil
                } else if part == "word" {
                    self.speakLocally(item)          // no server audio: fall back to the Mac voice
                }
                if Task.isCancelled { break }
            }
            self.loadingAudio = nil
            self.nowPlaying = nil
        }
    }

    func stopAudio() {
        playTask?.cancel()
        playTask = nil
        audio.stop()
        synth.stopSpeaking(at: .immediate)
        nowPlaying = nil
        loadingAudio = nil
    }

    private func fetchAudio(_ item: Item, _ part: String) async -> Data? {
        let cacheKey = "\(item.id)/\(part)/\(item.version)"
        if let d = audioCache[cacheKey] { return d }
        // a recording not made yet is recorded first (about 5-15 s); the page waits for it
        guard let link = try? await bridge.call("audioUrl", ["id": item.id, "part": part]), let url = URL(string: link),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        audioCache[cacheKey] = data
        return data
    }

    func regenerateDeep(_ item: Item) async {
        _ = try? await bridge.call("deep", ["id": item.id])
    }

    func speak(_ item: Item) { play(item, parts: ["word"]) }

    func speakLocally(_ item: Item) {
        var parts = [item.text]
        if let e = item.enrichment {
            if let ex = e.explanation, !ex.isEmpty { parts.append(ex) }
            if let s = e.examples?.first { parts.append(s) }
        } else if let c = item.context, !c.isEmpty {
            parts.append(c)
        }
        speak(parts.joined(separator: ". "), language: "en-US")
    }

    func speakTranslation(_ item: Item) {
        guard let t = item.enrichment?.translation, !t.isEmpty else { return }
        speak(t, language: Locale.current.identifier)
    }

    private func speak(_ text: String, language: String) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-US")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        synth.speak(u)
    }
}
