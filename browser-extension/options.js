const $ = (id) => document.getElementById(id);

chrome.storage.sync.get(["apiUrl", "token"]).then(({ apiUrl, token }) => {
  $("apiUrl").value = apiUrl || "";
  $("token").value = token || "";
});

$("save").onclick = async () => {
  await chrome.storage.sync.set({ apiUrl: $("apiUrl").value.trim(), token: $("token").value.trim() });
  flash("Saved");
};

$("test").onclick = async () => {
  const apiUrl = $("apiUrl").value.trim(), token = $("token").value.trim();
  try {
    const r = await fetch(apiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ text: "test from extension options", device: "browser", source_app: "browser" }),
    });
    flash(r.ok ? `OK (${r.status})` : `Failed: HTTP ${r.status}`);
  } catch (e) {
    flash("Failed: " + e.message);
  }
};

function flash(msg) { $("status").textContent = msg; setTimeout(() => ($("status").textContent = ""), 3000); }
