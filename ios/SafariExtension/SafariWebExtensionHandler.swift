import SafariServices

/// Receives the selection from the Safari button and stores it; the page never sees the server address or token.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let message = (context.inputItems.first as? NSExtensionItem)?.userInfo?[SFExtensionMessageKey] as? [String: Any]
        Task {
            var reply: [String: Any] = ["ok": false, "error": "Nothing selected."]
            if let text = Api.clean(message?["text"] as? String) {
                do {
                    try await Api.add(text, context: Api.clean(message?["context"] as? String), source: "Safari",
                                      url: message?["url"] as? String, title: message?["title"] as? String)
                    reply = ["ok": true]
                } catch {
                    reply = ["ok": false, "error": error.localizedDescription]
                }
            }
            let item = NSExtensionItem()
            item.userInfo = [SFExtensionMessageKey: reply]
            context.completeRequest(returningItems: [item])
        }
    }
}
