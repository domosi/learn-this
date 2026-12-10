import AppKit
import SwiftUI
import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSLog("login item: \(error)") }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var panel: NSPanel!
    var statusItem: NSStatusItem!
    var sideFrame: NSRect?
    var addItem: NSStatusItem!
    let menu = NSMenu()
    let quickAdd = QuickAdd()
    var adding = false
    var flashCount = 0
    /// Lines of text with a plus badge: "add this text".
    static let addSymbol = "text.badge.plus"

    func applicationDidFinishLaunching(_ n: Notification) {
        makePanel()
        makeStatusItem()
        panel.orderFrontRegardless()
    }

    func makePanel() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 340
        let frame = NSRect(x: screen.maxX - w - 8, y: screen.minY + 8, width: w, height: screen.height - 16)
        panel = NSPanel(contentRect: frame,
                        styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
                        backing: .buffered, defer: false)
        panel.title = "Learn this"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = true
        panel.minSize = NSSize(width: 280, height: 300)
        panel.setFrameAutosaveName("LearnThisPanel")
        panel.contentView = NSHostingView(rootView: ContentView().environmentObject(model))
        model.onToggleFullScreen = { [weak self] in self?.toggleFullScreen() }
    }

    /// Full screen = the panel fills the screen it is on (above the Dock, below the menu bar),
    /// behaves like a normal window and takes keyboard focus. Toggling again restores the side panel.
    @objc func toggleFullScreen() {
        if model.fullScreen {
            model.fullScreen = false
            panel.level = .floating
            panel.becomesKeyOnlyIfNeeded = true
            if let f = sideFrame { panel.setFrame(f, display: true, animate: true) }
            panel.setFrameAutosaveName("LearnThisPanel")
        } else {
            sideFrame = panel.frame
            panel.setFrameAutosaveName("")          // don't remember the big frame as the panel position
            let screen = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
            model.fullScreen = true
            panel.level = .normal
            panel.becomesKeyOnlyIfNeeded = false
            panel.orderFrontRegardless()
            panel.setFrame(screen, display: true, animate: true)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKey()
        }
    }

    /// Two menu bar icons: the book shows or hides the panel with one click (right-click: menu),
    /// the one next to it adds the text selected in the app in front.
    func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "LearnThisBook"
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "text.book.closed.fill", accessibilityDescription: "Learn this")
            b.toolTip = "Show or hide the Learn this panel (right-click for more)"
            b.target = self
            b.action = #selector(bookClicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        addItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        addItem.autosaveName = "LearnThisAdd"
        if let b = addItem.button {
            b.image = NSImage(systemSymbolName: Self.addSymbol, accessibilityDescription: "Add selected text")
            b.imagePosition = .imageLeading
            b.toolTip = "Add the selected text to Learn this"
            b.target = self
            b.action = #selector(addSelection)
        }
        quickAdd.onAdd = { [weak self] text in Task { await self?.send(text, from: "manual") } }

        menu.addItem(withTitle: "Add selected text", action: #selector(addSelection), keyEquivalent: "")
        menu.addItem(withTitle: "Show / Hide panel", action: #selector(togglePanel), keyEquivalent: "l")
        menu.addItem(withTitle: "Full screen / side panel", action: #selector(toggleFullScreen), keyEquivalent: "f")
        menu.addItem(withTitle: "Refresh now", action: #selector(refreshNow), keyEquivalent: "r")
        menu.addItem(withTitle: "Read latest aloud", action: #selector(speakLatest), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Learn this", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.target == nil { item.target = self }
    }

    @objc func bookClicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            statusItem.menu = menu              // attached only for this click, so a plain click stays a toggle
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePanel()
        }
    }

    @objc func addSelection() {
        guard !adding, let button = addItem.button else { return }
        guard Selection.isTrusted else {
            Selection.askForAccess()
            quickAdd.show(under: button, note: "To add the selection with one click, allow Learn this in System Settings › Privacy & Security › Accessibility. Until then, type or paste a word here.")
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            quickAdd.show(under: button, note: nil)
            return
        }
        adding = true
        Task {
            defer { adding = false }
            if let text = await Selection.read(from: app) {
                await send(text, from: app.localizedName ?? "mac-menubar")
            } else {
                quickAdd.show(under: button, note: "Nothing is selected. Type or paste a word.")
            }
        }
    }

    func send(_ text: String, from source: String) async {
        let ok = await model.capture(text, sourceApp: source)
        flash(symbol: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", label: ok ? text : "Not saved")
    }

    /// Show for a moment, in the menu bar itself, what was just added.
    func flash(symbol: String, label: String) {
        guard let b = addItem.button else { return }
        flashCount += 1
        let mine = flashCount
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        b.title = " " + (label.count > 24 ? label.prefix(23) + "…" : label)
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard mine == flashCount else { return }
            b.image = NSImage(systemSymbolName: Self.addSymbol, accessibilityDescription: "Add selected text")
            b.title = ""
        }
    }

    @objc func togglePanel() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
    @objc func refreshNow() { Task { await model.refresh() } }
    @objc func speakLatest() { if let it = model.items.first { model.play(it, parts: model.availableParts(it)) } }
    @objc func openSettings() { model.showSettings = true; panel.orderFrontRegardless() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.orderFrontRegardless(); return true
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
