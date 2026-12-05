# Experiments

Run on macOS 27.0.1, Apple Silicon, Xcode 27.2, 2026-12-01. Reproduce with `build/pmprobe` (see each section).
Raw per-event logs: `~/Library/Logs/Pointsman/events.jsonl` (router) and `sink.jsonl` (benchmark receiver).

## 1. Source-app detection — sender PID vs. frontmost app

Sent a link to the router from three different callers, all going through LaunchServices:

| Caller | Apple Event sender PID | App found from sender (self or ancestor) | Frontmost app at receive time |
|---|---|---|---|
| `pmprobe send` (NSWorkspace.open) | 80747 = pmprobe ✅ | — (process already exited) | Ghostty ❌ |
| `open -a Pointsman URL` | `open` process ✅ | Claude (terminal host) ✅ | Pointsman itself ❌ |
| `osascript … open location` | osascript ✅ | Claude (terminal host) ✅ | Sink ❌ |

**Observed:** `keySenderPIDAttr` is the original requester even though LaunchServices delivers the event.
Frontmost app was wrong 3/3 times (focus moves while the link is being handled).

**Recommendation:** sender PID → `NSRunningApplication`, falling back to the nearest GUI-app ancestor of the sender.
Never use frontmost app.

**Real click, Slack (Pointsman as default browser):** sender PID 82160 → `com.tinyspeck.slackmacgap` ✅.
Frontmost at receive time was Pointsman itself ❌ — confirms frontmost is useless.
Mail and Teams not yet clicked.

Automation note: agent-desktop's headless AX press and physical clicks on Slack's "Learn more" / Help-article links
never left Slack (they open in Slack's own Help panel), so a human click was needed for this check.

## 2. Fn / modifier detection — NSEvent.modifierFlags vs. CGEventSource

Both are captured and logged on every link (`modifiers.nsEvent_fn`, `cgHID_fn`, `cgSession_fn`).
The router currently treats Fn as held if *either* API reports it.

**Real Fn+click in Slack, built-in keyboard:** `NSEvent.modifierFlags`, `CGEventSource(.hidSystemState)` and
`CGEventSource(.combinedSessionState)` all reported Fn ✅. Routed to the picker.

**Recommendation:** `NSEvent.modifierFlags` alone is enough on the built-in keyboard; keep the union until an
external keyboard is tested. agent-desktop cannot synthesize Fn (its modifiers are shift/meta/ctrl/alt only).

## 3. Opening a specific browser profile

Rule routed `example.com/lrprofile` to Chrome "Profile 8" while Chrome was running.
Ground truth = the URL appearing in *that profile's* `History` database.

| Strategy | Landed in | Chrome main processes after | Router dispatch time |
|---|---|---|---|
| `open -na Chrome --args --profile-directory=…` | Profile 8 ✅ (not Default) | 1 (no duplicate instance) | 28 ms |
| `NSWorkspace.openApplication` + `createsNewApplicationInstance` + args | Profile 8 ✅ | 1 | 103 ms |

Firefox, legacy profile `default-release`, `open -na Firefox --args -P <name> -new-tab URL`:
cold (not running) → launched, URL in that profile's `places.sqlite` ✅; already running → second URL arrived as a tab,
still 1 process, no "already running" dialog ✅.

AppleScript was not tested for profiles: Chrome's AppleScript dictionary has no profile concept.

**Recommendation:** `open -na … --args` (current default). Same correctness, ~4× faster dispatch.

## 4. Latency added by the router

`pmprobe bench`: send a URL to a receiver app directly vs. through the router (rule → receiver).
Timestamps from `CLOCK_UPTIME_RAW` in both processes.

| | n | median | p90 |
|---|---|---|---|
| direct → receiver | 30 | 8.8 ms | 9.5 ms |
| via router, resident | 30 | 18.7 ms | 19.5 ms |
| via router, cold launch | 10 | 101.5 ms | 128.1 ms |

**Added by router:** ~10 ms resident (imperceptible), ~93 ms cold.
**Recommendation:** stay resident (LSUIElement agent + login item); never rely on launch-on-click.

## 5. Redirect unwrapping — offline vs. network

Offline (decoded from the URL itself, covered by golden tests): Outlook SafeLinks, Teams SafeLinks, Google `/url`
(incl. country domains), `slack-redir.net`, Facebook/Messenger/Instagram outbound, YouTube `/redirect`,
Proofpoint v2, Proofpoint v3 (simple case only — URLs with `*` substitutions need the encoded table; not done). Nested wrappers unwrap up to 5 deep.

Network-only (destination known only from the server): `t.co`, `bit.ly`, `aka.ms`, `lnkd.in`, … One HEAD request measured:

| URL | time |
|---|---|
| aka.ms/terminal | 445 ms |
| t.co/ | 235 ms |
| bit.ly/ | 178 ms |

**Recommendation:** no network resolution in the click path by default; it would cost 18–45× the router's own overhead
and leak every clicked link to the shortener. If added, make it opt-in and only for shortener hosts that a rule depends on.

## 6. Native-app routing

| App | Installed here | Handler check | Status |
|---|---|---|---|
| Zoom (`us.zoom.xos`) | yes | `zoommtg://` → Zoom ✅ (Zoom declares `zoommtg`, `zoomus`) | scheme verified; actual meeting join **not** exercised (a made-up meeting ID could be someone's real meeting) |
| Teams (`com.microsoft.teams2`) | no | `msteams:` → none | unverified translation |
| Figma (`com.figma.Desktop`) | no | `figma://` → none | unverified |
| Google Meet → Chrome | Chrome yes | n/a | routes to Chrome browser |

## Pending human checks

These need you, because they involve a macOS permission dialog or a physical key:

Done: Slack source detection, Fn on the built-in keyboard (2026-12-01).
Remaining, optional:
1. Click a link in Mail and Teams; check `source.senderBundleID` in `~/Library/Logs/Pointsman/events.jsonl`.
2. Fn+click on an external keyboard.
3. To undo the default browser: System Settings › Desktop & Dock › Default web browser.

## 7. Listing browser profiles in the picker (macOS 27)

Chrome's and Firefox's data folders (`~/Library/Application Support/Google/Chrome`, `…/Firefox`) carry a
`com.apple.macl` protection tag. Reading `Local State` / `profiles.ini` from Pointsman failed with
"Operation not permitted" (EPERM), even though a terminal with broader access could read them.

| Attempt | Lists profiles | Opens link in chosen profile |
|---|---|---|
| No grant | ❌ EPERM | ✅ |
| User picks `Application Support` (parent) in an open panel, bookmark kept | ❌ EPERM | ✅ |
| App Sandbox + parent-folder grant | ❌ EPERM | — |
| App Sandbox + grant of each browser folder | ✅ all 6 profiles | ❌ link never reached Chrome (sandbox drops launch arguments) |
| **No sandbox + grant of each browser folder** | ✅ all 6 profiles, survives restart | ✅ landed in Profile 8 (verified in its History DB) |

**Recommendation (implemented):** unsandboxed app; "Grant Access to Browser Profiles…" opens one panel per browser,
*inside* that browser's folder, so one click on Grant Access grants exactly that folder.
Also available as `open pointsman://grant-profiles`.

Gotchas found:
- Opening the panel at the parent with the folder name preselected did not select it; users granted the parent. Opening *inside* the folder fixed it.
- An App Store build needs the sandbox. None of the launch methods in §7a work there; `NSUserUnixTask` does (§7e), and so does a companion browser extension (§7b).
- Ad-hoc signed dev builds may need re-granting after a rebuild (the code signature changes).
- Windows (picker, grant panel) must open on the screen with the mouse; `NSScreen.main` put them on the other display.

## 8. Which apps belong in the picker

Info.plist can't tell browsers from terminals: iTerm, kitty and T3 Code declare `http`/`https` and HTML the same way
Chrome does. Filtering on "handles https AND HTML" still showed iTerm, T3 Code and kitty. Implemented: an explicit
known-browser list (`ProfileParser.knownBrowsers`).

## 7a. Opening a profile from inside the App Sandbox

Question: can a sandboxed (App Store-eligible) app open a link in a specific Chrome profile?
Harness: `experiments/sandbox-launch/` (sandboxed, ad-hoc signed `SandboxProbe.app`). Each method sent
`https://example.com/?t=<run>-<method>` to Chrome **Profile 8** (not the last-used profile) while Chrome was running.
Proof: each profile's `History` DB, checked after 30 s. Run `sbx231704`, 2026-12-01.

| Method (sandboxed) | API result | Landed in |
|---|---|---|
| `NSWorkspace.openApplication` + `arguments` | ok | nowhere (arguments dropped) |
| same, `createsNewApplicationInstance` | ok | nowhere |
| `NSWorkspace.open([url], withApplicationAt:)` + `--profile-directory` | ok | **Default** (URL kept, profile argument dropped) |
| `Process` `/usr/bin/open -na … --args` | exit 0 | nowhere |
| `Process` exec Chrome binary directly | exit 5 (Chrome's crashpad denied by the inherited sandbox) | nowhere |

Result: the sandbox strips launch arguments on every path tried, so no plain sandboxed method reaches a chosen profile.
Not tested: sandbox temporary-exception entitlements (App Review may reject them). The extension route works: §7b.

## 7b. Opening a profile from the sandbox via a companion extension

Harness: `experiments/extension-relay/`. `RelayProbe.app` is sandboxed with only `com.apple.security.network.server`
and runs a WebSocket server on `127.0.0.1:47811`. An MV3 extension (`extension/`) in each profile connects, says hello
with a random id kept in `chrome.storage.local`, and opens any URL it is sent with `chrome.tabs.create`.
Mapping id → profile folder: the id is stored in `<profile>/Local Extension Settings/<ext id>/`, so the app can find
it by scanning profile folders (it already has read access to them after Grant Access).

Browser: Chrome for Testing 158, fresh user-data-dir with Profile A and Profile B, extension via `--load-extension`
(branded Chrome no longer accepts that flag; real users would install it from the Chrome Web Store).
Profile A was last used. Run `ext232907`, 2026-12-01. Proof: each profile's `History` DB.

| Sent to | Landed in | Latency (relay log, 1 s resolution) |
|---|---|---|
| Profile B (not last used) | Profile B only ✅ | same second |
| Profile A | Profile A only ✅ | same second |
| Profile B again | Profile B only ✅ | same second |
| Profile B after 95 s idle (MV3 worker sleep risk) | Profile B only ✅ | same second |

Result: a sandboxed, App Store-eligible app **can** open links in a chosen profile, via a companion extension.
Costs: the user installs the extension once per profile; the app must be running (it is, as the default browser);
if Chrome isn't running, the app has to launch it first and wait for the extension to connect (not tested).
Found and fixed: concurrent startup events minted two ids per profile; `clientId()` is now memoized (fix not re-run).
Not tested: Firefox (WebExtensions has the same APIs), Chrome closed at click time, Web Store review.

## 7c. Opening a profile from the sandbox via Chrome's SingletonSocket

A running Chrome listens on `<user data dir>/SingletonSocket` (a symlink into `$TMPDIR/com.google.Chrome.*/`).
A second `chrome` process normally connects there and sends its command line as
`START\0<cwd>\0<argv0>\0<arg>…` and Chrome replies `ACK`. Sending `--profile-directory=Profile 8 <url>` this way
needs no launch arguments. Harness: `experiments/singleton-socket/` (one binary, one sandboxed bundle per entitlement set).
Profile 8 was not the last-used profile. Runs `sock093356`, `sock093433`, `sock093452`, 2026-12-02. Proof: each profile's `History` DB.

| Sender | connect() | Landed in |
|---|---|---|
| Unsandboxed shell (python) | ✅ ACK | Profile 8 only ✅ |
| Sandboxed, no exceptions | ❌ EPERM | — |
| + `network.client` | ❌ EPERM | — |
| + `temporary-exception.files.absolute-path.read-write` `/private/var/folders/` | ❌ EPERM | — |
| + same exception, exact socket folder | ❌ EPERM | — |
| + `temporary-exception.sbpl` `(allow network-outbound (remote unix-socket (subpath "/private/var/folders")))` | ✅ ACK | Profile 8 only ✅ |

Result: the socket route works only when the sandbox gets a custom SBPL rule; file exceptions don't grant socket connects.
As far as known, App Review does not accept `temporary-exception.sbpl`, so this is not an App Store route. It does work
for the unsandboxed build (the extra `open -na` process could be skipped) and needs no extension.
See §7d: a shipping App Store link router does it with plain sandbox entitlements.

## 7d. What a shipping sandboxed link router is entitled to

Read the public code-signing entitlements (`codesign -d --entitlements`) of a commercial link router's trial build
that lists and opens Chrome profiles (no decompiling; the download was deleted right after). 2026-12-02.

- `com.apple.security.app-sandbox`, `com.apple.security.files.user-selected.read-write`, `com.apple.security.network.client`. Nothing else: no temporary exceptions.
- Its docs say profile support stops working if the browser folder's Files & Folders permission is revoked.

So a plain sandbox plus a user-granted browser folder is enough to open profiles. Tested here and **failed**
(`experiments/granted-socket/`, run `gsock103606`, same three entitlements, Chrome folder granted via an open event, `scoped=true`):

| Route | Result |
|---|---|
| SingletonSocket through the granted folder's symlink | ❌ EPERM |
| SingletonSocket at the resolved `$TMPDIR` path | ❌ EPERM |

Answered in §7e: it passes arguments through a script run with `NSUserUnixTask`, not through the sandboxed launch APIs.

## 7e. How a sandboxed app gets launch arguments through: `NSUserUnixTask`

Why §7a failed: Apple documents that `NSWorkspace.OpenConfiguration.arguments` is ignored when the caller is sandboxed.
A process tracer (`experiments/unix-task/trace.sh`, polls `ps` every 5 ms) showed it directly: from the sandbox, every
launch path below starts a new browser process with **no arguments at all**. The unsandboxed control got them.
Harness: `experiments/unix-task/` (sandboxed, ad-hoc signed, the same three entitlements as §7d). Target: a copy of
Chrome for Testing with Profile A (last used) and Profile B. Run `r195331`, 2026-12-03/05. Proof: each profile's `History` DB.

| Method (sandboxed) | Argv of the new browser process | Landed in |
|---|---|---|
| `openApplication` ± `createsNewApplicationInstance` | none | nowhere |
| `open([url], withApplicationAt:)` ± `createsNewApplicationInstance` | none | nowhere |
| deprecated `launchApplication(at:options:configuration:)` `.arguments` | none | nowhere |
| `LSOpenFromURLSpec` new instance | none | nowhere |
| Unsandboxed control (`openurls-new`) | `--profile-directory=Profile B` | — |
| **`NSUserUnixTask` running `~/Library/Application Scripts/<bundle id>/open.sh` = `exec /usr/bin/open "$@"`** | `--profile-directory=Profile B <url>` | **Profile B only ✅** |

What pointed here: the shipping router of §7d (public signing metadata and bundle file list only; no decompiling) says in
its docs that it passes `--profile-directory`, and its bundle carries a two-line `Resources/Script/open.sh`.
Scripts in the Application Scripts folder run **outside** the sandbox (that is what the folder is for), with only the
three plain entitlements. This is an App Store route.

The catch: the sandboxed app can't install the script itself. Writing to its own Application Scripts folder failed with
EPERM (`write-scripts`). Apple's documented way is an `NSOpenPanel` opened at that folder, so the user grants it
once and the app copies the script in. Not tested here: that panel step, and Firefox (`-P <profile>`).
