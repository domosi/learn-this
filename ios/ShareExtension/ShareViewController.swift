import UIKit
import UniformTypeIdentifiers

/// "Learn this" in the share sheet: saves the shared text at once and shows a short confirmation.
final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .label
        label.numberOfLines = 3
        label.textAlignment = .center
        label.text = "Saving…"
        let card = UIView()
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
        ])
        Task { await save() }
    }

    private func save() async {
        var text: String?
        var page: String?
        for item in (extensionContext?.inputItems as? [NSExtensionItem]) ?? [] {
            if text == nil { text = Api.clean(item.attributedContentText?.string) }
            for p in item.attachments ?? [] {
                if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    if let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL { page = u.absoluteString }
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String, let c = Api.clean(s) { text = c }
                }
            }
        }
        // Sharing a whole page gives only its address: there is no word to learn in that.
        if let t = text, t == page || URL(string: t)?.scheme?.hasPrefix("http") == true { text = nil }

        var message = "Select a word first, then tap Share."
        if let text {
            do {
                try await Api.add(text, source: "share", url: page)
                message = "Saved “\(text.count > 60 ? String(text.prefix(59)) + "…" : text)”"
            } catch {
                message = error.localizedDescription
            }
        }
        label.text = message
        try? await Task.sleep(nanoseconds: text == nil ? 2_000_000_000 : 900_000_000)
        extensionContext?.completeRequest(returningItems: nil)
    }
}
