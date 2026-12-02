# Pointsman verification map

This directory is the maintained source for verifying Pointsman's user-facing behavior. Read this index, then use the matching feature file as the recipe. `pmverify` means `.claude/skills/verify-pointsman/bin/pmverify`, run from the repo root.

## Baseline preconditions

- `pmverify build` succeeded on the current checkout.
- `pmverify launch` started a fresh run and `pmverify doctor` prints no `FAIL`.
- The run's config is the seed: primary = Sink (`dev.pointsman.Sink`), alternative = picker, built-in app routes off, no rules.
- Never drive `build/Pointsman.app` (the user's default browser). Only the verify build.

## Driving conventions

- Write each feature's config to a file and apply it with `pmverify config <file>`. Do not edit the user's `~/Library/Application Support/Pointsman/config.json`.
- Put a fresh `T=$(pmverify token <name>)` into every test URL.
- Deliver links with `pmverify send`, never `pmverify route`, when proving.
- Route to Sink unless the journey is about a real browser or profile.
- Restore the seed config (`pmverify cleanup && pmverify launch`) between features that change config.

## Proof and skip reporting

- Record the routing event (destination and trace) **and** the side effect (Sink line, browser history, history.json entry, or screenshot).
- Run `pmverify evidence` before cleanup; cite paths under `.verify-artifacts/<run-id>/`.
- A sub-feature that needs physical keys or another app's click is *not verified* unless a human or an explicitly allowed headed run did it. Report the exact reason; never mark it verified through a different entry point.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, then exactly four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with pmverify`, `Gotchas`.

## Features

- [Routing rules and link cleaning](./routing-rules.md): rules by website, path, source app and regex; tracking removal, redirect unwrapping, force HTTPS, transform scripts.
- [Browser picker](./picker.md): the picker panel from the Fn key, an "ask every time" primary, a rule, or the URL scheme; its contents and keyboard.
- [Browser profiles](./profiles.md): listing Chrome/Firefox profiles (needs the per-folder grant) and opening links in a chosen profile.
- [URL scheme and multi-link open](./url-scheme.md): `pointsman:open` with `url=` (repeatable), `app=`, `profile=`, `privateBrowser:`, `prompt`.
- [Settings and History windows](./settings-history.md): Settings tabs, live config reload, History recording.
- [Chrome extension](./chrome-extension.md): sending links from inside Chrome to Pointsman (toolbar button, context menu) via native messaging.
