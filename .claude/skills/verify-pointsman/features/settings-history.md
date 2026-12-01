# Settings and History windows

Settings has six tabs (General, Browsers, Rules, Apps, Advanced, Extras) that edit the same JSON config the app routes with; History lists every opened link with its source, destination and reason.

## Sub-features

- `settings-open` Settings opens from the menu (⌘,), on first launch, on reopening the app, and via `pointsman:settings`.
- `settings-tabs` each tab renders its controls.
- `settings-live-reload` hand edits to `config.json` take effect within 1 s without a link.
- `settings-rule-tester` Rules › Try it shows where a typed URL would go.
- `history-record` each opened link is appended with destination and reason.
- `history-window` History (⌘Y) shows, searches, reopens and copies entries.

## How to get to it (user POV)

- Menu bar icon › Settings… / History….
- Open Pointsman from Finder or Spotlight while it runs.

## Driving it with pmverify

Preconditions:

- Baseline from the README; a display is attached and unlocked.

- **settings-open.** `pmverify send "pointsman:settings"` (times out waiting for an event: expected). `pmverify windows` lists `Pointsman Settings`. `pmverify shot settings` saves the General tab.
- **settings-tabs.** Click a tab headlessly: `agent-desktop click "$(agent-desktop find --app 'Pointsman Verify' --name Rules | jq -r '.data[0].ref_id')"`, then `pmverify shot settings-rules`. Repeat for Browsers, Apps, Advanced, Extras. Each image shows its controls (Browsers: list with toggles and Key fields; Rules: list + "Try it").
- **settings-live-reload.** Edit the run's `config.json` (e.g. `pmverify config` with `"forceHTTPS": true`), then `T=$(pmverify token rl); pmverify send "http://example.com/?lr=$T"` → Sink receives `https://…`.
- **history-record.** After any send, `pmverify history` contains the URL with `destination` and `reason`.
- **history-window.** Not reachable via the URL scheme. Menu bar › History… needs a menu-bar click (headed). Report it as not verified unless a headed run is allowed.

## Gotchas

- Settings and History windows open on the main display by default; screenshots work for any display.
- The menu bar menu itself cannot be opened headlessly; its items are covered indirectly (Settings via the URL scheme, primary/Fn choices via config).
- The verify build's Settings shows "Pointsman is not your default browser": expected, it must never become default.
- `agent-desktop` needs Accessibility permission for the terminal host; `agent-desktop status` shows it.
