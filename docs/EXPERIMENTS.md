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
- An App Store build would need the sandbox, which blocks the profile launch. Distribution outside the App Store (already the plan) avoids this.
- Ad-hoc signed dev builds may need re-granting after a rebuild (the code signature changes).
- Windows (picker, grant panel) must open on the screen with the mouse; `NSScreen.main` put them on the other display.

## 8. Which apps belong in the picker

Info.plist can't tell browsers from terminals: iTerm, kitty and T3 Code declare `http`/`https` and HTML the same way
Chrome does. Filtering on "handles https AND HTML" still showed iTerm, T3 Code and kitty. Implemented: an explicit
known-browser list (`ProfileParser.knownBrowsers`).
