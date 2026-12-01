---
name: verify-pointsman
description: Drive a real, isolated Pointsman (macOS menu-bar link router / browser picker) and capture proof that a feature works — routing rules, link cleaning, the browser picker, Chrome/Firefox profiles, the pointsman: URL scheme, Settings and History windows. Use after changing anything under Sources/ or Resources/, before claiming a Pointsman behavior works, or when a user reports a link opening in the wrong place.
---

# Verify Pointsman

Pointsman is a macOS menu-bar app. Its surface is **links**: macOS hands it every clicked http(s) link as an Apple Event (`kAEGetURL`), it routes the link, and opens a browser, profile, app or a picker window. Secondary surfaces: the picker panel, the Settings window, the History window, the menu bar menu, the `pointsman:` URL scheme, macOS Services.

The user's own Pointsman (`build/Pointsman.app`, bundle `dev.pointsman.Pointsman`) is probably their **default browser**. Never drive, restart or reconfigure it. Verification uses a separate build, `build/Pointsman Verify.app` (bundle `dev.pointsman.Pointsman.verify`): same binary, claims no links by default, and keeps config, history and logs in a per-run folder via `POINTSMAN_DATA_DIR`.

Everything goes through one helper, run from the repo root:

```bash
.claude/skills/verify-pointsman/bin/pmverify <command>
```

Below, `pmverify` means that path.

## Launch

```bash
pmverify build      # swift build + bundles: Pointsman.app, Pointsman Verify.app, Sink.app, pmprobe (~20 s)
pmverify launch     # prints: ready: run=<id> pid=<pid> data=<dir> artifacts=<dir>
```

`launch` refuses to start when a verification instance already runs. It seeds `config.json` with **primary = the Sink test app** (`dev.pointsman.Sink`) and built-in app routes off, so a plain link never opens a real browser. It is ready when `"event":"launched"` appears in `<data>/logs/events.jsonl`; `launch` waits for that (10 s budget).

Sink is a headless test app that appends every URL it receives to `~/Library/Logs/Pointsman/sink.jsonl`. It is the stand-in for "the browser opened this exact URL".

## Doctor

Run first, and again whenever anything looks off:

```bash
pmverify doctor
```

It checks: run dir exists, pid alive, pid is *this repo's* verify build, process started after the binary was built (no stale binary), exactly one verify instance, launch event logged, config parses, Sink built and not a stale process from an older build (a stale Sink silently logs to an old path; `launch` replaces it), and that the user's default browser is **not** the verify build. Any `FAIL` line exits 1: fix it or `pmverify cleanup && pmverify launch` before driving.

## Drive

| Need | Command |
|---|---|
| Set the run's config (rules, primary, toggles). Applied within 1 s. | `pmverify config path/to/config.json` |
| Deliver a link exactly as a click from another app would (Apple Event via LaunchServices). Prints the new log event(s). | `pmverify send '<url>'` |
| Send a control command | `pmverify send 'pointsman:open?url=<enc>&prompt'` — also `pointsman:settings`, `pointsman:grant-profiles` |
| Dry-run the router against the run's config (no app involved) | `pmverify route '<url>' [sourceBundleID] [fn]` |
| A unique marker to put in test URLs (evidence collection greps for the run id) | `T=$(pmverify token <name>)` |
| Wait until Sink received a URL containing a marker | `pmverify sink "$T"` |
| Read recent routing events / history | `pmverify events 5`, `pmverify history` |
| List the instance's on-screen windows (picker, Settings, History) | `pmverify windows` |
| Screenshot every on-screen window of the instance | `pmverify shot <name>` |
| Prove a link landed in a Chrome profile | `pmverify chrome-history "Profile 8" "$T"` |

Each event line in `events.jsonl` is JSON: `url` (after routing), `destination` (e.g. `profile(com.google.Chrome, Profile 8)`, `app(dev.pointsman.Sink)`, `prompt`), `trace` (why: `unwrap:…`, `strip:…`, `rule:<name>`, `builtin:zoom`, `https`, `primary`, `modifier:fn`, `forced`), `source` (sender PID / bundle ID), `modifiers`, `picker` (titles shown, for prompts), `error`.

Feature recipes: [features/README.md](features/README.md).

What cannot be driven headlessly:
- **Keys in the picker** (1–9, letters, arrows, ⌘C, ⇧, ⌥, ⌃) and **real clicks in other apps** need physical input. agent-desktop's headless `press` is refused for the borderless picker ("no verified focused element"). Use `agent-desktop … --headed` only after the user explicitly allows mouse/keyboard control; otherwise mark those sub-features *not verified* and say why.
- **Fn detection** needs a human holding the Fn key. `pmverify send` always reports no modifiers.
- **Services** ("Open URLs with Pointsman") are only registered by the user's main build, so they cannot target the verify instance.

## Evidence

Artifacts go to `.verify-artifacts/<run-id>/` in the repo (git-ignored) and survive cleanup:
- `events.jsonl`, `config.json`, `history.json`: copied by `pmverify evidence` (and automatically by `cleanup`)
- `sink.jsonl`: Sink lines containing the run id
- `<name>-<window id>.png`: from `pmverify shot`

Proof standards:
- Drive the real path: `pmverify send` (Apple Event through LaunchServices), not `pmverify route`. `route` is for predicting, never for proving.
- Capture the action **and** the end state: the routing event (destination + trace), **and** the side effect: Sink receiving the exact final URL, the Chrome profile's history containing it, `history.json` gaining the entry, or a screenshot of the window.
- For anything visual (picker, Settings, History), take a screenshot after the action, and name the window it came from.
- Opening real browsers is a side effect on the user's machine (a new tab). Prefer Sink. Route to a real browser or profile only for profile/browser journeys, with `example.com` URLs carrying a token.

## Cleanup

```bash
pmverify cleanup
```

It copies evidence, stops the verify instance by its recorded pid (after checking the pid still runs the verify binary), stops Sink only if it was not already running before `launch`, and deletes the run's scratch folder. It never kills by process name and never touches the user's Pointsman. Artifacts stay in `.verify-artifacts/<run-id>/`. Run it after every failed attempt too.

## Helpers

- `bin/pmverify`: the only entry point (commands above; `pmverify help` lists them).
- `build/pmprobe` (built by `pmverify build`): `send <app> <url>`, `route-config <config> <url>`, `windows <pid>`, `handler <url>`, `bench <router.app> <sink.app> [n] [--cold]` for latency.
