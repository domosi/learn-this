// Service worker: owns the context menu, reads settings, POSTs to the ingest API.

const MENU_ID = "learn-this";

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: MENU_ID,
    title: 'Learn this: "%s"',
    contexts: ["selection"],
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === MENU_ID && tab?.id) capture(tab.id);
});

chrome.commands.onCommand.addListener((cmd, tab) => {
  if (cmd === "learn-selection" && tab?.id) capture(tab.id);
});

chrome.action.onClicked.addListener(() => chrome.runtime.openOptionsPage());

async function capture(tabId) {
  // Ask the page for the selection plus its sentence/paragraph.
  let results;
  try {
    results = await chrome.scripting.executeScript({ target: { tabId }, func: extractSelection });
  } catch (e) {
    return notify("Learn this", "Cannot read this page (browser-internal page?).");
  }
  const sel = results?.[0]?.result;
  if (!sel || !sel.text) return notify("Learn this", "Nothing selected.");

  const { apiUrl, token } = await chrome.storage.sync.get(["apiUrl", "token"]);
  if (!apiUrl || !token) {
    chrome.runtime.openOptionsPage();
    return notify("Learn this", "Set the API URL and token first.");
  }

  const body = {
    text: sel.text,
    context: sel.sentence,
    paragraph: sel.paragraph,
    source_url: sel.url,
    source_title: sel.title,
    source_app: "browser",
    device: "browser",
    captured_at: new Date().toISOString(),
    lang: "en",
  };

  try {
    const r = await fetch(apiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify(body),
    });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    notify("Saved for learning", sel.text);
  } catch (e) {
    notify("Learn this: failed", String(e.message || e));
  }
}

function notify(title, message) {
  chrome.notifications.create({
    type: "basic",
    iconUrl: "icons/icon128.png",
    title,
    message: message.slice(0, 200),
  });
}

// Runs inside the page. Returns the selected text, the sentence that contains
// it, the enclosing paragraph (block element), and the page URL/title.
function extractSelection() {
  const selection = window.getSelection();
  const text = selection?.toString().trim();
  if (!text) return null;

  const range = selection.getRangeAt(0);
  let node = range.commonAncestorContainer;
  if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;

  // Walk up to the nearest block-level element to use as "paragraph".
  const BLOCK = /^(P|LI|DIV|TD|TH|BLOCKQUOTE|H[1-6]|ARTICLE|SECTION|DD|DT|PRE|FIGCAPTION|SUMMARY)$/;
  let block = node;
  while (block && block !== document.body && !BLOCK.test(block.tagName)) block = block.parentElement;
  if (!block || block === document.body) block = node;

  const paragraph = (block.innerText || block.textContent || "").replace(/\s+/g, " ").trim();

  // Find the sentence inside the paragraph that contains the selection.
  let sentence = "";
  const idx = paragraph.indexOf(text);
  if (idx >= 0) {
    // Sentence boundaries: . ! ? followed by space/end; avoid splitting on "e.g." style abbreviations crudely.
    const re = /[^.!?]*(?:[.!?]+["')\]]*(?=\s|$)|$)/g;
    let m, pos = 0;
    while ((m = re.exec(paragraph)) !== null) {
      if (m[0].length === 0) { re.lastIndex++; continue; }
      const start = pos, end = pos + m[0].length;
      if (idx >= start && idx < end) { sentence = m[0].trim(); break; }
      pos = end;
      // skip whitespace between sentences
      while (pos < paragraph.length && /\s/.test(paragraph[pos])) pos++;
      re.lastIndex = pos;
    }
  }
  if (!sentence) sentence = paragraph.slice(0, 300);

  return {
    text,
    sentence,
    paragraph: paragraph.slice(0, 2000),
    url: location.href,
    title: document.title,
  };
}
