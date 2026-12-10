import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var feed = Feed.shared
    @State private var newWord = ""
    @State private var status: String?
    @State private var showSettings = !Settings.isConfigured
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Add a word or phrase", text: $newWord)
                            .focused($typing)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit(add)
                        if !newWord.isEmpty { Button("Add", action: add) }
                    }
                    if let status = status ?? feed.status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Latest words") {
                    if feed.words.isEmpty {
                        Text("Select text in any app, tap Share, then Learn this.").foregroundStyle(.secondary)
                    }
                    ForEach(feed.words) { w in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.text).font(.headline)
                            if let t = w.enrichment?.translation, !t.isEmpty {
                                Text(t).foregroundStyle(.tint)
                            } else if w.enrichment_status == "pending" {
                                Text("Translating…").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Learn this")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            .background(BridgeHolder(web: feed.web).frame(width: 0, height: 0))
            .sheet(isPresented: $showSettings, onDismiss: { feed.connect() }) { SettingsView() }
            .task { feed.connect() }
            .onChange(of: phase) { _, p in if p == .active { feed.connect() } }
        }
    }

    func add() {
        guard let text = Api.clean(newWord) else { return }
        Task {
            do {
                try await Api.add(text, source: "typed")
                newWord = ""
                status = "Saved “\(text)”"
            } catch {
                status = error.localizedDescription
            }
        }
    }

}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var server = Settings.server
    @State private var token = Settings.token
    @State private var result = ""
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://your-project.web.app", text: $server)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Token", text: $token)
                    Button("Import from iCloud Drive") { importing = true }
                } header: { Text("Server") } footer: {
                    Text("Import reads learn-this.json from iCloud Drive › Shortcuts, the same file your Mac uses.")
                }
                Section {
                    Button("Test") { save(); Task { await test() } }
                    if !result.isEmpty { Text(result).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Ways to add a word") {
                    Label("Select text, tap Share, then Learn this. In the share sheet, Edit Actions lets you pin it to the top.", systemImage: "square.and.arrow.up")
                    Label("In Safari: turn on Learn this under Settings › Apps › Safari › Extensions. A button then appears next to selected text.", systemImage: "safari")
                    Label("Anywhere else: the Shortcuts app has an “Add a word” action for the Action button, Back Tap or Control Center.", systemImage: "bolt")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { save(); dismiss() } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { picked in
                guard case .success(let url) = picked else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                struct Shared: Decodable { var server: String; var token: String }
                if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Shared.self, from: data) {
                    server = s.server; token = s.token; save()
                    result = "Imported. Tap Test to check it."
                } else {
                    result = "That file has no server and token in it."
                }
            }
        }
    }

    func save() { Settings.server = server; Settings.token = token }

    func test() async {
        result = "Connecting…"
        result = await Feed.shared.check()
    }
}
