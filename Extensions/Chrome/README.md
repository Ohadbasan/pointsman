# Pointsman for Chrome

Links clicked *inside* a browser never reach the default browser, so Pointsman can't see them.
This extension hands them over: Pointsman then shows its picker.

- Right-click a link › **Open Link with Pointsman**
- Right-click a page, or click the toolbar button › **Open Page with Pointsman**

Works in Chrome and other Chromium browsers (Edge, Brave, Vivaldi, Chromium).

## Install (until it's in the Chrome Web Store)

1. Open Pointsman once. It installs its helper into each browser (logged as `native-host-installed`).
2. In Chrome, go to `chrome://extensions` and turn on **Developer mode** (top right).
3. Click **Load unpacked** and choose this folder (`Extensions/Chrome`).
4. Repeat steps 2–3 in each Chrome profile you use.

## How it works

The extension calls `chrome.runtime.sendNativeMessage("dev.pointsman.pointsman", {url, prompt})`.
Chrome starts the Pointsman binary as a native messaging host (manifest in
`<browser data folder>/NativeMessagingHosts/dev.pointsman.pointsman.json`, written by the app on launch).
The host forwards the link to the running app as `pointsman:open?url=…&prompt&source=<browser bundle ID>`.
No page access, no web requests. The `key` in `manifest.json` fixes the extension ID the host allows.
