// Option+click on a link sends it to Pointsman instead of the page or Chrome handling it (Chrome would download it).
// Capture phase on window, so it runs before page scripts such as WhatsApp Web's own link handlers.

function linkURL(e) {
  for (const el of e.composedPath()) {
    if (el instanceof Element && el.matches("a[href], area[href]")) return el.href;
  }
  return null;
}

function isOptionClick(e) {
  return e.altKey && !e.metaKey && !e.ctrlKey && !e.shiftKey && e.button === 0;
}

function swallow(e) {
  e.preventDefault();
  e.stopImmediatePropagation();
}

// Swallow the whole gesture, so the page never sees a click it might act on.
for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup"]) {
  window.addEventListener(type, (e) => { if (isOptionClick(e) && linkURL(e)) swallow(e); }, true);
}

window.addEventListener("click", (e) => {
  if (!isOptionClick(e)) return;
  const url = linkURL(e);
  if (!url || !/^https?:/i.test(url)) return;
  swallow(e);
  chrome.runtime.sendMessage({ open: url });
}, true);
