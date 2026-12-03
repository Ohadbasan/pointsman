// Hands links to the Pointsman app, which shows its picker. Links clicked inside a browser never reach the
// default browser, so this is the way in from Chrome. Transport: native messaging to the Pointsman binary
// (host "dev.pointsman.pointsman", installed by the app into each Chromium browser's data folder).

const HOST = "dev.pointsman.pointsman";

async function send(url, prompt = true) {
  if (!/^https?:/i.test(url)) return { ok: false, error: "not a web link" };
  try {
    return await chrome.runtime.sendNativeMessage(HOST, { url, prompt });
  } catch (e) {
    // Host missing: Pointsman isn't installed, or hasn't been opened since install.
    chrome.action.setBadgeText({ text: "!" });
    chrome.action.setTitle({ title: "Pointsman app not found. Install and open Pointsman, then try again." });
    return { ok: false, error: String(e?.message ?? e) };
  }
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({ id: "link", title: "Open Link with Pointsman", contexts: ["link"] });
  chrome.contextMenus.create({ id: "page", title: "Open Page with Pointsman", contexts: ["page"] });
});

chrome.contextMenus.onClicked.addListener((info) => {
  const url = info.menuItemId === "link" ? info.linkUrl : info.pageUrl;
  if (url) send(url);
});

chrome.action.onClicked.addListener((tab) => {
  if (tab.url) send(tab.url);
});

// Option+click on a link (click.js).
chrome.runtime.onMessage.addListener((msg) => {
  if (msg?.open) send(msg.open);
});
