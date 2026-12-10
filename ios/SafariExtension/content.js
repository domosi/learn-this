// Shows a small "Learn this" button under selected text. One tap saves the word with its sentence.
(() => {
  if (window.__learnThis) return;
  window.__learnThis = true;
  const MAX = 300;
  let button, timer, hideTimer;

  function make() {
    button = document.createElement("div");
    button.setAttribute("role", "button");
    button.style.cssText = [
      "position:fixed", "z-index:2147483647", "display:none", "padding:9px 16px", "border-radius:20px",
      "background:#2b6ce0", "color:#fff", "font:600 15px -apple-system,system-ui,sans-serif",
      "box-shadow:0 2px 10px rgba(0,0,0,.3)", "user-select:none", "-webkit-user-select:none",
      "-webkit-touch-callout:none", "cursor:pointer", "white-space:nowrap",
    ].join(";");
    // Act on touchstart/mousedown and cancel it, so the tap does not clear the selection first.
    const act = (e) => { e.preventDefault(); e.stopPropagation(); save(); };
    button.addEventListener("touchstart", act, { passive: false });
    button.addEventListener("mousedown", act);
    document.documentElement.appendChild(button);
  }

  function selection() {
    const sel = window.getSelection();
    if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
    const text = sel.toString().replace(/\s+/g, " ").trim();
    if (!text || text.length > MAX) return null;
    return { sel, text, range: sel.getRangeAt(0) };
  }

  // The sentence around the selection, taken from its paragraph.
  function sentence(range, text) {
    let node = range.commonAncestorContainer;
    if (node.nodeType !== 1) node = node.parentElement;
    const block = node && node.closest("p,li,blockquote,td,dd,h1,h2,h3,h4,h5,h6,figcaption,div,article,section");
    const para = ((block || node || document.body).innerText || "").replace(/\s+/g, " ").trim();
    const at = para.indexOf(text);
    if (at < 0) return "";
    const parts = para.match(/[^.!?]+[.!?]+["')\]]*\s*|[^.!?]+$/g) || [para];
    let pos = 0;
    for (const p of parts) {
      if (at >= pos && at < pos + p.length) return p.trim().slice(0, 500);
      pos += p.length;
    }
    return para.slice(0, 300);
  }

  function place() {
    const s = selection();
    if (!s) { hide(); return; }
    if (!button) make();
    clearTimeout(hideTimer);
    const rects = s.range.getClientRects();
    const last = rects[rects.length - 1] || s.range.getBoundingClientRect();
    button.textContent = "Learn this";
    button.style.background = "#2b6ce0";
    button.style.display = "block";
    const w = button.offsetWidth, h = button.offsetHeight;
    // Below the selection, clear of the handles; above it when there is no room below.
    let top = last.bottom + 30;
    if (top + h > window.innerHeight - 8) top = Math.max(8, (rects[0] || last).top - h - 60);
    const left = Math.min(Math.max(8, last.left + last.width / 2 - w / 2), window.innerWidth - w - 8);
    button.style.top = top + "px";
    button.style.left = left + "px";
  }

  function hide() { if (button) button.style.display = "none"; }

  function save() {
    const s = selection();
    if (!s) { hide(); return; }
    button.textContent = "Saving…";
    browser.runtime.sendMessage({ type: "learn", payload: {
      text: s.text, context: sentence(s.range, s.text), url: location.href, title: document.title,
    } }).then((reply) => {
      const ok = reply && reply.ok;
      button.textContent = ok ? "Saved" : (reply && reply.error) || "Not saved";
      button.style.background = ok ? "#1e8e3e" : "#c5221f";
      hideTimer = setTimeout(hide, ok ? 1200 : 3500);
    }).catch(() => {
      button.textContent = "Not saved";
      button.style.background = "#c5221f";
      hideTimer = setTimeout(hide, 3500);
    });
  }

  document.addEventListener("selectionchange", () => { clearTimeout(timer); timer = setTimeout(place, 350); });
  window.addEventListener("scroll", () => { if (button && button.style.display !== "none" && button.textContent === "Learn this") place(); }, { passive: true });
})();
