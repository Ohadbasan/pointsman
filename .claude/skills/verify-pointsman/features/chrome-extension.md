# Chrome extension (Extensions/Chrome)

Sends a link or page from inside Chrome to Pointsman via native messaging; Pointsman shows the picker.

## Sub-features
- **toolbar** — toolbar button sends the current page (needs `activeTab`, else `tab.url` is empty).
- **option-click** — `click.js` content script: Option+click on a link is swallowed (no page handler, no download) and sent via `send()`.
- **context-link / context-page** — right-click menu items.
- **host** — Pointsman binary started by Chrome with `chrome-extension://<id>/`; forwards `pointsman:open?…&prompt&source=<browser>`.
- **host-install** — app writes `NativeMessagingHosts/dev.pointsman.pointsman.json` into each Chromium data folder on launch (not for verify runs).

## How to get to it (user POV)
Load unpacked from `Extensions/Chrome` in `chrome://extensions`, then right-click a link › Open Link with Pointsman, or click the toolbar icon.

## Driving it with pmverify + Chrome for Testing
Branded Chrome ignores `--load-extension`; use Playwright's Chrome for Testing with its own data dir, so the user's Chrome is untouched.
```bash
pmverify launch
D=<scratch>/cft; mkdir -p "$D/NativeMessagingHosts"
# host manifest pointing at the verify build (Chrome reads <user-data-dir>/NativeMessagingHosts when --user-data-dir is set)
printf '{"name":"dev.pointsman.pointsman","description":"verify","path":"%s","type":"stdio","allowed_origins":["chrome-extension://nncnohppboicjgeakomkjakncbjbhimo/"]}' \
  "$PWD/build/Pointsman Verify.app/Contents/MacOS/Pointsman Verify" > "$D/NativeMessagingHosts/dev.pointsman.pointsman.json"
"$HOME/Library/Caches/ms-playwright/chromium-*/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing" \
  --user-data-dir="$D" --load-extension="$PWD/Extensions/Chrome" --remote-debugging-port=9412 --no-first-run https://example.com/ &
T=$(pmverify token ext)
node .claude/skills/verify-pointsman/bin/cft-toolbar.mjs 9412 nncnohppboicjgeakomkjakncbjbhimo "https://example.com/?t=$T"
pmverify events 1   # destination prompt, trace forced-prompt, url with $T
pmverify shot ext-picker   # header reads "from Google Chrome for Testing"
```
Option+click: serve a page with a link (give it an `onclick` that sets `document.title`), reload it once after Chrome starts,
then `Input.dispatchMouseEvent` moved/pressed/released with `modifiers: 1` (Alt) on the link. Proof: the `forced-prompt` event,
the picker shot, and `document.title` unchanged. Repeat with `modifiers: 0`: title changes, no event.

Proof: the event plus the screenshot. Stop the test Chrome by the pid you started.

## Gotchas
- The host manifest needs `description`; without it Chrome reports "Specified native messaging host not found."
- Content scripts don't reach tabs that were open before the extension loaded (incl. the start URL with `--load-extension`): reload the page.
- Context menu items can't be clicked over CDP; they share `send()` with the toolbar path, so only the toolbar is proven.
- The MV3 worker sleeps when idle; `Extensions.triggerAction` wakes it. Evaluating in the worker (`/json` service_worker target) only works while it's awake.
- The picker needs focus while Chrome is in front: the host opens the app with `activates = true`. Without it the picker closes after ~0.5 s (`picker-dismissed` event, reason `lost-focus`).
- If the user is clicking around during the run, the picker can be dismissed by them (`frontmost` in the event shows who took focus).
