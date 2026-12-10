import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: Model

    var filtered: [Item] {
        let q = model.query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return model.items }
        return model.items.filter {
            $0.text.lowercased().contains(q)
            || ($0.enrichment?.translation ?? "").lowercased().contains(q)
            || ($0.context ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.showSettings {
                SettingsView()
            } else if model.showArchive {
                ArchiveView()
            } else {
                list
            }
        }
        .frame(minWidth: 280, minHeight: 300)
        .background {
            if model.fullScreen {
                Button("") { model.toggleFullScreen() }.keyboardShortcut(.cancelAction).opacity(0)
            }
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.book.closed.fill").foregroundStyle(.tint)
            Text("Learn this").font(.headline)
            if !model.newIds.isEmpty {
                Text("\(model.newIds.count) new")
                    .font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor)).foregroundStyle(.white)
                    .onTapGesture { model.markAllSeen() }
            }
            Spacer()
            if let err = model.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(err)
            }
            Button { model.toggleFullScreen() } label: {
                Image(systemName: model.fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless).help(model.fullScreen ? "Back to side panel (Esc)" : "Full screen (⌃⌘F)")
            .keyboardShortcut("f", modifiers: [.command, .control])
            Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Reconnect (the list updates by itself)")
            Button { model.showSettings = false; model.showArchive.toggle() } label: {
                Image(systemName: model.showArchive ? "list.bullet" : "archivebox")
            }
            .buttonStyle(.borderless).help(model.showArchive ? "Back to your words" : "Archived words")
            Button { model.showSettings.toggle() } label: { Image(systemName: model.showSettings ? "list.bullet" : "gearshape") }
                .buttonStyle(.borderless).help("Settings")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    var list: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                TextField("Add a word or phrase", text: $model.newWord)
                    .textFieldStyle(.plain)
                    .onSubmit { Task { await model.addManualWord() } }
                    .help("Press Return to add. Optional: word | sentence it appeared in")
                if !model.newWord.isEmpty {
                    Button("Add") { Task { await model.addManualWord() } }.buttonStyle(.borderless)
                }
            }
            .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.08)))
            .padding(.horizontal, 8).padding(.top, 8)
            if let msg = model.addStatus {
                Text(msg).font(.caption).foregroundStyle(.orange).padding(.horizontal, 12).padding(.top, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search words", text: $model.query).textFieldStyle(.plain)
            }
            .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            .padding(8)
            if model.items.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
                    Text(model.error ?? "No words yet. Select text anywhere and use “Learn this”.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).font(.callout).padding()
                    Spacer()
                }
            } else {
                ScrollView {
                    if model.fullScreen {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14, alignment: .top)], spacing: 14) {
                            ForEach(filtered) { item in
                                ItemCard(item: item, isNew: model.newIds.contains(item.id))
                            }
                        }
                        .padding(20)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(filtered) { item in
                                ItemCard(item: item, isNew: model.newIds.contains(item.id))
                            }
                        }
                        .padding(8)
                    }
                }
            }
            footer
        }
    }

    var footer: some View {
        VStack(spacing: 0) {
            if let gone = model.pendingDelete {
                HStack(spacing: 8) {
                    Image(systemName: "archivebox").foregroundStyle(.secondary)
                    Text("Archived “\(gone.text)”").lineLimit(1)
                    Spacer()
                    Button("Undo") { model.undoArchive() }.keyboardShortcut("z", modifiers: .command)
                }
                .font(.callout)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.primary.opacity(0.08))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            counts
        }
        .animation(.easeOut(duration: 0.15), value: model.pendingDelete?.id)
    }

    var counts: some View {
        HStack {
            Text("\(model.items.count) words").font(.caption).foregroundStyle(.secondary)
            if !model.archived.isEmpty {
                Button("\(model.archived.count) archived") { model.showArchive = true }
                    .buttonStyle(.link).font(.caption)
            }
            Spacer()
            if let t = model.lastRefresh {
                Text("updated \(t.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
    }
}

struct ItemCard: View {
    @EnvironmentObject var model: Model
    let item: Item
    let isNew: Bool
    var expanded: Bool { model.expanded.contains(item.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.text).font((model.fullScreen ? Font.title2 : Font.title3).weight(.semibold)).textSelection(.enabled)
                Spacer()
                PlayButton(item: item, parts: ["word"], help: "Say the word")
                Button { Task { await model.retry(item) } } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .disabled(item.enrichment_status == "pending")
                    .help("Regenerate translation and explanation")
                Button { model.archive(item) } label: { Image(systemName: "archivebox") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Archive (kept for 30 days, then deleted)")
            }
            translationLine
            if let e = item.enrichment, let ex = e.explanation, !ex.isEmpty {
                Text(ex).font(.callout).foregroundStyle(.primary.opacity(0.85)).textSelection(.enabled)
                    .lineLimit(expanded ? nil : 2)
            }
            if expanded { details }
            HStack(spacing: 6) {
                Text(sourceLine).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(isNew ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isNew ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                if expanded { model.expanded.remove(item.id) } else { model.expanded.insert(item.id) }
            }
            model.markSeen(item.id)
        }
        .contextMenu {
            Button("Copy word") { copy(item.text) }
            if let t = item.enrichment?.translation { Button("Copy translation") { copy(t) } }
            if let u = item.source_url, let url = URL(string: u) { Button("Open source page") { NSWorkspace.shared.open(url) } }
            Button("Regenerate") { Task { await model.retry(item) } }
            Divider()
            Button("Archive") { model.archive(item) }
        }
    }

    @ViewBuilder var translationLine: some View {
        switch item.enrichment_status {
        case "done":
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.enrichment?.translation ?? "").font(.body.weight(.medium)).foregroundStyle(Color.accentColor).textSelection(.enabled)
                if let pos = item.enrichment?.part_of_speech, !pos.isEmpty {
                    Text(pos).font(.caption).foregroundStyle(.secondary)
                }
                if let ipa = item.enrichment?.pronunciation, !ipa.isEmpty {
                    Text(ipa).font(.caption).foregroundStyle(.secondary)
                }
            }
        case "pending":
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Translating…").font(.caption).foregroundStyle(.secondary) }
        case "error":
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                if let at = item.nextTry("translate") {
                    Text("Translation failed, trying again at \(at)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(item.enrichment_error ?? "Translation failed").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Button("Retry now") { Task { await model.retry(item) } }.buttonStyle(.link).font(.caption)
            }
        default:
            Text("No translation (server has no Gemini key)").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder var details: some View {
        if let c = item.context, !c.isEmpty {
            Text("“\(c)”").font(.callout.italic()).foregroundStyle(.secondary).textSelection(.enabled)
        }
        switch item.deep_status {
        case "done":
            if let d = item.deep { DeepSection(item: item, deep: d) }
        case "pending":
            HStack(spacing: 6) {
                Image(systemName: "clock").foregroundStyle(.secondary)
                Text(deepWaitingText).font(.caption).foregroundStyle(.secondary)
                Button("Make it now") { Task { await model.regenerateDeep(item) } }.buttonStyle(.link).font(.caption)
            }
            .padding(.top, 4)
            quickExamples
        case "error":
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text("Deeper explanation failed").font(.caption).foregroundStyle(.secondary)
                Button("Try again") { Task { await model.regenerateDeep(item) } }.buttonStyle(.link).font(.caption)
            }
            quickExamples
        default:
            quickExamples
        }
    }

    var deepWaitingText: String {
        guard let j = item.jobs?["deep"], let at = item.nextTry("deep") else { return "Deeper explanation is being prepared" }
        return j.attempts > 0 ? "Deeper explanation: Gemini was busy, trying again at \(at)" : "Deeper explanation scheduled for \(at)"
    }

    @ViewBuilder var quickExamples: some View {
        if let ex = item.enrichment?.examples, !ex.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(ex, id: \.self) { s in
                    HStack(alignment: .top, spacing: 4) { Text("•"); Text(s).textSelection(.enabled) }.font(.callout)
                }
            }
        }
        if let n = item.enrichment?.notes, !n.isEmpty {
            Text(n).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    var sourceLine: String {
        var parts: [String] = []
        if let t = item.source_title, !t.isEmpty { parts.append(t) }
        else if let a = item.source_app, !a.isEmpty { parts.append(a) }
        if let d = item.receivedDate { parts.append(d.formatted(.relative(presentation: .named))) }
        return parts.joined(separator: " · ")
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

/// Archived words: each can come back, or be deleted for good before its 30 days are up.
struct ArchiveView: View {
    @EnvironmentObject var model: Model

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Archive").font(.headline)
                Spacer()
                Button("Back to words") { model.showArchive = false }.buttonStyle(.link)
            }
            .padding(.horizontal, 10).padding(.top, 10)
            Text("Archived words are deleted after 30 days. Restore one to bring it back to your list.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
            if model.archived.isEmpty {
                Spacer()
                Image(systemName: "archivebox").font(.largeTitle).foregroundStyle(.secondary)
                Text("The archive is empty").foregroundStyle(.secondary).font(.callout).padding()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.archived) { item in row(item) }
                    }
                    .padding(8)
                }
            }
        }
    }

    func row(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.text).font(.body.weight(.semibold)).lineLimit(2)
                Spacer()
                Button { Task { await model.restore(item) } } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).help("Bring back to your words")
                Button { model.confirmDelete = item.id } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Delete for good now")
            }
            if let t = item.enrichment?.translation, !t.isEmpty {
                Text(t).font(.callout).foregroundStyle(Color.accentColor).lineLimit(1)
            }
            if model.confirmDelete == item.id {
                HStack(spacing: 10) {
                    Text("Delete for good? This can't be undone.").font(.caption)
                    Spacer()
                    Button("Cancel") { model.confirmDelete = nil }.buttonStyle(.link).font(.caption)
                    Button("Delete", role: .destructive) { Task { await model.deleteForever(item) } }.font(.caption)
                }
            } else {
                Text(item.purgeText).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: Model

    var body: some View {
        Form {
            Section("Server") {
                TextField("URL", text: $model.draftUrl, prompt: Text("https://your-project.web.app"))
                SecureField("Token", text: $model.draftToken)
            }
            Section {
                Toggle("Open at login", isOn: $model.launchAtLogin)
                    .onChange(of: model.launchAtLogin) { _, v in LoginItem.set(v) }
            }
            HStack {
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
                Button("Test") { Task { model.settingsStatus = await model.testConnection() } }
                Spacer()
            }
            if !model.settingsStatus.isEmpty { Text(model.settingsStatus).font(.caption).foregroundStyle(.secondary) }
            Text("Server and token are shared via iCloud Drive › Shortcuts › learn-this.json").font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
        }
        .formStyle(.grouped)
        .onAppear {
            model.draftUrl = model.config.serverUrl
            model.draftToken = model.config.token
            model.launchAtLogin = LoginItem.isEnabled
            model.settingsStatus = ""
        }
    }

    func save() {
        var c = model.config
        c.serverUrl = model.draftUrl.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        c.token = model.draftToken.trimmingCharacters(in: .whitespacesAndNewlines)
        c.save()
        model.config = c
        model.connect(force: true)
        model.settingsStatus = "Saved"
        if c.isConfigured { model.showSettings = false }
    }
}


/// Play / stop button for one or more audio parts of a card.
struct PlayButton: View {
    @EnvironmentObject var model: Model
    let item: Item
    let parts: [String]
    var label: String? = nil
    var help: String = "Play"

    var active: Bool { parts.count == 1 ? model.isActive(item, parts[0]) : model.isActive(item) }
    var ready: Bool { parts.allSatisfy { (item.audio_ready ?? []).contains($0) } }
    var loading: Bool { model.loadingAudio != nil && model.nowPlaying == nil && active }

    var body: some View {
        Button {
            if active { model.stopAudio() } else { model.play(item, parts: parts) }
        } label: {
            HStack(spacing: 4) {
                if loading { ProgressView().controlSize(.mini) }
                else { Image(systemName: active ? "stop.fill" : (ready ? "speaker.wave.2.fill" : "speaker.wave.2")) }
                if let label { Text(label) }
            }
        }
        .buttonStyle(.borderless)
        .help(active ? "Stop" : (ready ? help : help + " (not recorded yet: takes a few seconds)"))
    }
}

/// The longer explanation: meaning, explained examples, a two-voice conversation and word notes.
struct DeepSection: View {
    @EnvironmentObject var model: Model
    let item: Item
    let deep: Deep

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PlayButton(item: item, parts: model.availableParts(item), label: "Play all", help: "Play the word, explanation, examples and conversation")
                    .font(.callout.weight(.medium))
                Spacer()
                if item.recordingsWaiting > 0 {
                    Text("\(item.recordingsWaiting) recording\(item.recordingsWaiting == 1 ? "" : "s") still being made")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)

            if let m = deep.meaning, !m.isEmpty {
                section("Meaning", part: "explanation") {
                    Text(m).textSelection(.enabled)
                    ForEach(deep.other_meanings ?? [], id: \.self) { o in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Also: \(o.meaning)").textSelection(.enabled)
                            Text(o.example).italic().foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
            }
            if let ex = deep.examples, !ex.isEmpty {
                section("Examples", part: "examples") {
                    ForEach(Array(ex.enumerated()), id: \.offset) { n, e in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(n + 1). \(e.sentence)").fontWeight(.medium).textSelection(.enabled)
                            Text(e.explanation).foregroundStyle(.primary.opacity(0.8)).textSelection(.enabled)
                            if let t = e.translation, !t.isEmpty {
                                Text(t).italic().foregroundStyle(Color.accentColor).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            if let lines = deep.dialogue, !lines.isEmpty {
                section("Conversation", part: "dialogue") {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(l.speaker).fontWeight(.semibold)
                                .foregroundStyle(l.speaker == "Anna" ? Color.pink : Color.blue)
                                .frame(width: 40, alignment: .leading)
                            Text(l.text).textSelection(.enabled)
                        }
                    }
                }
            }
            if model.availableParts(item).contains("notes") {
                section("Notes", part: "notes") {
                    if let c = deep.collocations, !c.isEmpty {
                        subsection("Word partners") { Text(c.joined(separator: "  ·  ")).textSelection(.enabled) }
                    }
                    if let sim = deep.similar_words, !sim.isEmpty {
                        subsection("Similar words") {
                            ForEach(sim, id: \.self) { w in
                                (Text(w.word).fontWeight(.semibold) + Text(" — \(w.difference)")).textSelection(.enabled)
                            }
                        }
                    }
                    if let m = deep.common_mistakes, !m.isEmpty {
                        subsection("Watch out") { Text(m).textSelection(.enabled) }
                    }
                }
            }
        }
        .font(.callout)
    }

    func subsection<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    func section<C: View>(_ title: String, part: String? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                if let part { PlayButton(item: item, parts: [part], help: "Play \(title.lowercased())").font(.caption) }
            }
            content()
        }
    }
}
