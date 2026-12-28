# Features

Legend: ✅ verified end-to-end on a real Mac · 🧪 built + unit-tested or compiled, not yet exercised by hand · ❌ not built

## Routing

| Feature | Pointsman | Status |
|---|---|---|
| Become default browser, "Get Started" | Settings › General shows status + Make Default; first launch opens Settings | ✅ |
| Primary browser in menu bar | Menu › Primary Browser list with checkmark | 🧪 |
| Alternative browser when holding Fn | Settings › General / menu › When Holding Fn | ✅ (Fn detection verified, built-in keyboard) |
| Rules by website | `hosts` (domain + subdomains, `*.x`, path prefix) | ✅ |
| Rules by source app | `sourceApps` (sender PID of the Apple Event) | ✅ (Slack) |
| Rule → browser / profile / app / prompt | all destination types | ✅ profile + browser; 🧪 app, prompt |
| Rule → run a Shortcut with the link | `shortcut` destination via `shortcuts run` | 🧪 |
| Rule "Transform URL" (JavaScript) | per-rule `transform` script | 🧪 unit-tested |
| Transform all URLs before rules (JavaScript, logged on failure) | `globalTransform` | 🧪 unit-tested |
| Built-in: Meet → Chrome; Zoom, Teams, Figma → desktop apps | Settings › Apps, per-app toggles | 🧪 (Zoom scheme verified; Teams/Figma not installed) |
| Resolve known redirect wrappers | SafeLinks, Google, Slack, FB, IG, YouTube, Proofpoint | ✅ golden tests |
| Short URL expansion | opt-in, one HEAD request, 1.5 s budget | 🧪 |
| Tracking parameter removal | hand-maintained list | ✅ golden tests |
| Force HTTPS except local addresses | Extras toggle | 🧪 unit-tested |
| Send links from inside Chrome (Option+click, context menu, toolbar button) | Chrome extension (content script for Option+click) + native messaging host in the app | ✅ toolbar and Option+click → picker (Chrome for Testing), Option+click on WhatsApp Web (real Chrome); 🧪 context menu |

## Browser prompt (picker)

| Feature | Pointsman | Status |
|---|---|---|
| Prompt for all links / some apps / Fn only | primary = Ask Every Time / rule → prompt / alternative | ✅ Fn; 🧪 others |
| Shows browsers **and profiles** | all Chrome + Firefox profiles, coloured profile badges | ✅ |
| Private window entries | per browser, hidden by default, enable in Browsers | 🧪 |
| Number keys / custom letter per browser | 1–9 + Settings › Browsers › Key | 🧪 (needs a real keypress) |
| Arrow keys, ⌃⇥ / ⌃⇧⇥ cycle, Return/Space select | yes | 🧪 |
| ⌘-click → always open this website there | creates/updates a domain rule | 🧪 (RuleFactory unit-tested) |
| Right-click → create rule, new window | Open / Background / New Window (Chromium) / Always Open Here / Copy | 🧪 |
| ⌥ shows Copy / Share | yes | 🧪 |
| ⇧ or ⌘C copies the link | yes | 🧪 |
| ⌃ opens in background | yes (`open -g`; the browser may still come forward) | 🧪 |
| Shown on the screen you're using | screen with the mouse | ✅ |

## Profiles

| Feature | Pointsman | Status |
|---|---|---|
| Profile as primary / in prompt / in rule | yes | ✅ |
| "Grant access to browser profiles" | one panel per browser folder, opened inside it | ✅ (macOS 27 `com.apple.macl`, see EXPERIMENTS §7) |
| Chromium family + Firefox/Zen profiles | Chrome, Edge, Brave, Vivaldi, Chromium + Firefox, Zen | ✅ Chrome, Firefox; 🧪 others |
| Private windows (Chromium, Firefox) | `--incognito` / `-private-window` | 🧪 |

## Menu bar, windows, system integration

| Feature | Pointsman | Status |
|---|---|---|
| In the open menu, 1–9 sets the primary browser; Option-click or ⌥1–⌥9 launches it | alternate menu items | 🧪 |
| History window | History… (⌘Y): search, open again, open with picker, copy | ✅ entries recorded |
| Log | Settings › General › Show Log (JSON lines) | ✅ |
| Keyboard shortcuts: open copied link in primary / alternative | Settings › Advanced (global hotkeys) | 🧪 |
| Remove leading "mailto:" when copying emails | Extras toggle | ✅ |
| System Services "Open URLs with …" / "… Prompt" (⌥ forces prompt, ⇧ background) | both services | ✅ Open URLs; 🧪 Prompt variant |
| Open many URLs at once | Services, URL scheme with repeated `url=` | ✅ |
| URL scheme `…:open?url=&prompt&app=&profile=`, `privateBrowser:` | `pointsman:open?…` same parameters | ✅ app+profile, multiple URLs; 🧪 private |
| Command line `defaults write … defaultBrowser` | edit `config.json` (reloaded within 1 s) or the URL scheme | ✅ (different mechanism) |
| Launch at login | Settings › General (SMAppService) | 🧪 |
| Copy URL as a browser choice | `copy` destination | 🧪 |

## Not built

| Feature | Why not yet |
|---|---|
| Safari and Firefox extensions | Chrome extension is built (see Routing). Safari needs an Xcode app extension; Firefox needs its own native-host manifest. |
| Shortcuts app actions (Open URLs, Set Default Browser, …) | App Intents need an Xcode project build; this repo builds with SwiftPM. Rules can already *run* shortcuts. |
| Passing context (source app etc.) to shortcuts | Shortcut gets the link text only. |
| Spotify → Apple Music conversion | Possible today as a rule with a transform script; not packaged. |
| Settings sync / import-export UI | Config is one JSON file: copy it. |
