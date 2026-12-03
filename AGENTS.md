# AGENTS.md

Instructions for coding agents (Claude Code, Codex, Cursor, …) working in or installing Pointsman.

## Install Pointsman for a user

Requirements: macOS 14+, Xcode command line tools with a Swift 6 toolchain (`swift --version`).

```bash
git clone https://github.com/Ohadbasan/pointsman.git && cd pointsman
make install     # builds, copies to /Applications, (re)starts it
```

Three steps only the user can do. macOS and Chrome won't let an agent do them. Tell the user exactly this:

1. **Make it the default browser.** Settings opens on first launch: click **Make Default…**, then **Use "Pointsman"** in the macOS dialog.
   Or: menu bar icon › Settings… › General.
2. **Grant access to browser profiles** (to list Chrome/Firefox profiles): menu bar icon ›
   **Grant Access to Browser Profiles…** › click **Grant Access** in each panel. Don't navigate elsewhere in the panel.
3. **Optional, for links clicked inside Chrome:** `chrome://extensions` › turn on **Developer mode** › **Load unpacked** ›
   choose `<clone>/Extensions/Chrome`. Once per Chrome profile. Then Option+click a link in Chrome opens the picker.
   After `git pull`, click the reload icon on the extension's card and reload open tabs. Tip: copy the path first
   (`printf '%s' "$PWD/Extensions/Chrome" | pbcopy`); in the file dialog, ⌘⇧G, ⌘V, Enter.

Check the install:

```bash
build/pmprobe handler https://example.com            # -> dev.pointsman.Pointsman /Applications/Pointsman.app once default
tail -3 ~/Library/Logs/Pointsman/events.jsonl        # one JSON line per routed link
ls ~/Library/Application\ Support/Google/Chrome/NativeMessagingHosts/dev.pointsman.pointsman.json   # extension helper
```

Notes:
- The build is ad-hoc signed. If macOS blocks the first launch: System Settings › Privacy & Security › **Open Anyway**.
- Each rebuild changes the signature, so macOS may forget the profile grant. Repeat step 2 if the picker stops listing profiles.
- User config is one file: `~/Library/Application Support/Pointsman/config.json`, reloaded within 1 s of an edit.
  Its format is in the README's "Rules" section. Don't overwrite it without asking: it holds the user's rules.
- Fn+click works for links clicked in other apps (Slack, Mail, …), never inside a browser. That is what the extension is for.

## Develop

| Task | Command |
|---|---|
| Unit + golden-corpus routing tests | `make test` |
| Build all bundles into `build/` | `make app` |
| Build + install to /Applications | `make install` |
| Latency benchmark | `make bench` |

Layout:
- `Sources/PointsmanCore`: pure routing (rules, unwrapping, tracking removal, URL scheme parsing, native messaging format). No AppKit.
  Every behavior change here gets a test in `Tests/PointsmanCoreTests` (add URL cases to `Fixtures/corpus.json`).
- `Sources/PointsmanApp`: menu-bar app, picker, Settings, History, launcher, native messaging host (`NativeHost.swift`).
- `Extensions/Chrome`: MV3 extension. Its manifest `key` fixes the ID that `NativeMessaging.extensionIDs` allows; keep them in sync.
- `docs/EXPERIMENTS.md`: measurements behind design choices (why no App Sandbox, how profiles are opened). Read it before changing the launcher.

Conventions: Swift 6 toolchain with `swiftLanguageModes: [.v5]`; app code is `@MainActor`.
The app is deliberately unsandboxed, because the sandbox drops browser launch arguments (EXPERIMENTS §7a–7d).

## Verify a change in the real app

Use the project skill `.claude/skills/verify-pointsman/` (`SKILL.md`, helper `bin/pmverify`). It drives a separate
"Pointsman Verify" build with its own data folder and a test receiver app, so the user's installed Pointsman is never touched.

```bash
.claude/skills/verify-pointsman/bin/pmverify build
.claude/skills/verify-pointsman/bin/pmverify launch
.claude/skills/verify-pointsman/bin/pmverify doctor
.claude/skills/verify-pointsman/bin/pmverify send 'https://example.com/?t=x'
.claude/skills/verify-pointsman/bin/pmverify cleanup
```

Don't restart, reconfigure or send test links to the user's `/Applications/Pointsman.app` unless they ask.
It is their default browser.
