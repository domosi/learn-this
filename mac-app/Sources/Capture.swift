import AppKit
import ApplicationServices

/// Reads the text selected in another app, for the menu bar "add" button.
/// Needs the Accessibility permission (System Settings › Privacy & Security › Accessibility).
@MainActor
enum Selection {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system dialog that leads to the Accessibility list.
    static func askForAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    private enum Answer { case text(String), empty, unknown }

    static func read(from app: NSRunningApplication) async -> String? {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 1.0)
        switch viaAccessibility(el) {
        case .text(let s): return s
        case .empty: return nil
        case .unknown: break
        }
        // Electron and Chromium apps build their accessibility tree only when asked; this makes the next read direct.
        AXUIElementSetAttributeValue(el, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        return clean(await viaCopy())
    }

    private static func viaAccessibility(_ app: AXUIElement) -> Answer {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return .unknown }
        let focused = ref as! AXUIElement
        var sel: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute as CFString, &sel) == .success else { return .unknown }
        if let s = clean(sel as? String) { return .text(s) }
        // An empty answer is only reliable from real text controls; web areas often report nothing while text is selected.
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(focused, kAXRoleAttribute as CFString, &role)
        let reliable = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]
        return reliable.contains(role as? String ?? "") ? .empty : .unknown
    }

    /// Fallback: press ⌘C in the front app, read the clipboard, then put the old clipboard back.
    private static func viaCopy() async -> String? {
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
        }
        let before = pb.changeCount
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: down)   // 8 = C
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
        var text: String?
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if pb.changeCount != before { text = pb.string(forType: .string); break }
        }
        if pb.changeCount != before {
            pb.clearContents()
            let items = saved.map { pairs -> NSPasteboardItem in
                let i = NSPasteboardItem()
                for (t, d) in pairs { i.setData(d, forType: t) }
                return i
            }
            if !items.isEmpty { pb.writeObjects(items) }
        }
        return text
    }

    /// One line, single spaces; nil when nothing is left.
    static func clean(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return t.isEmpty ? nil : t
    }
}

/// Small box under the menu bar "add" button to type or paste a word when nothing is selected.
@MainActor
final class QuickAdd: NSObject, NSTextFieldDelegate {
    private let popover = NSPopover()
    private let field = NSTextField()
    private let note = NSTextField(wrappingLabelWithString: "")
    var onAdd: ((String) -> Void)?

    override init() {
        super.init()
        field.placeholderString = "Word or phrase"
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 210).isActive = true
        let button = NSButton(title: "Add", target: self, action: #selector(submit))
        let row = NSStackView(views: [field, button])
        row.spacing = 8
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 270
        let stack = NSStackView(views: [note, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        let vc = NSViewController()
        vc.view = stack
        popover.contentViewController = vc
        popover.behavior = .transient
    }

    func show(under button: NSStatusBarButton, note text: String?) {
        note.stringValue = text ?? ""
        note.isHidden = (text ?? "").isEmpty
        field.stringValue = ""
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        window?.makeFirstResponder(field)
    }

    @objc private func submit() {
        guard let text = Selection.clean(field.stringValue) else { NSSound.beep(); return }
        popover.performClose(nil)
        onAdd?(text)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        submit()
        return true
    }
}
