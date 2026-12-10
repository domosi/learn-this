// Passes the selection from the page to the app, which stores it on the server.
browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type !== "learn") return;
  browser.runtime.sendNativeMessage("application.id", message.payload)
    .then((reply) => sendResponse(reply || { ok: false, error: "No answer from the app." }))
    .catch((e) => sendResponse({ ok: false, error: String(e && e.message || e) }));
  return true;
});
