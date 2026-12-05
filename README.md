<p align="center">
  <img src="docs/assets/icon-256.png" width="128" alt="Pointsman icon: a railway switch with a signal lamp">
</p>

<h1 align="center">Pointsman</h1>

<p align="center"><b>Every link, down the right track.</b><br>
A macOS menu-bar app that sends each link to the right browser, profile or app.</p>

---

A pointsman is the railway worker who throws the switch that sends each train onto the right line. Pointsman does that for links. Set it as your default browser, and every link you click goes:

- **to a Chrome or Firefox profile.** Work links open in your work profile, personal ones in yours.
- **by website or by the app you clicked in.** Slack links can go to one place, Mail links to another.
- **into desktop apps.** Zoom, Teams and Figma links open in their apps; Meet goes to Chrome.
- **through a picker when you hold Fn (🌐).** Every browser and profile, one keypress away.
- **cleaned first.** Tracking parameters removed, Outlook SafeLinks and other redirect wrappers unwrapped.
- **from inside Chrome too.** Option+click a link, right-click it, or click the toolbar button, with the [Chrome extension](Extensions/Chrome/README.md).

It adds about **10 ms** per link (measured: [docs/EXPERIMENTS.md](docs/EXPERIMENTS.md) §4).

<p align="center">
  <img src="docs/assets/picker.png" width="480" alt="The Pointsman picker">
</p>

## Install

**With Homebrew** (macOS 14+, Apple silicon or Intel):

```bash
brew install --cask ohadbasan/pointsman/pointsman
```

**With a coding agent:** ask it to "install Pointsman from https://github.com/Ohadbasan/pointsman following AGENTS.md". It builds and installs; you click the three things macOS and Chrome reserve for you.

**From source:**

```bash
make install    # builds and installs /Applications/Pointsman.app (ad-hoc signed)
make app        # build only, into build/
make test       # unit + golden-corpus routing tests
```

The build is ad-hoc signed, not notarized, so the first launch of a source build needs right-click › Open (or System Settings › Privacy & Security › Open Anyway). The Homebrew install doesn't.

Settings opens on first launch: click **Make Default…** and approve macOS's dialog.
To list browser profiles, choose **Grant Access to Browser Profiles…** from the menu bar icon and click Grant Access once per browser.
For links inside Chrome, load the extension: `chrome://extensions` › Developer mode › **Load unpacked** › `Extensions/Chrome` in a clone, or
`/Applications/Pointsman.app/Contents/Resources/ChromeExtension` (once per profile).

## Use

| Do | Get |
|---|---|
| Click a link | It opens where your rules say, or in your primary browser |
| Hold Fn (🌐) and click | The picker: `1`–`9` or a letter picks; `⌘`-click = always open this site here; `⌃` = background; `⇧`/`⌘C` = copy; `⌥` = copy/share |
| Menu bar icon | Primary browser or profile, Fn browser, `⌥`-click to launch a browser, History (`⌘Y`), Settings (`⌘,`) |
| Select text with links › Services | **Open URLs with Pointsman** (hold `⌥` for the picker) |
| Inside Chrome (Option+click a link, right-click it, or the toolbar button) | The picker, via the [Chrome extension](Extensions/Chrome/README.md). Fn+click can't work inside a browser: those clicks never leave it. |

<p align="center">
  <img src="docs/assets/settings.png" width="620" alt="Pointsman settings">
</p>

## Rules

Settings › Rules (with a live "Try it" tester), or `⌘`-click a browser in the picker. Everything lives in one plain JSON file,
`~/Library/Application Support/Pointsman/config.json`, reloaded within a second of any edit:

```json
{
  "primary": { "type": "browser", "bundleID": "com.apple.Safari" },
  "alternative": { "type": "prompt" },
  "rules": [
    { "name": "Slack links → work Chrome",
      "sourceApps": ["com.tinyspeck.slackmacgap"],
      "destination": { "type": "profile", "bundleID": "com.google.Chrome", "profile": "Profile 8" } },
    { "name": "Org GitHub in Firefox",
      "hosts": ["github.com/acme"],
      "destination": { "type": "browser", "bundleID": "org.mozilla.firefox" } }
  ]
}
```

- **Destinations:** `browser`, `profile`, `private`, `app`, `shortcut`, `copy`, `prompt`.
- **Matchers** (all given must match): `hosts` (domain + subdomains, `*.x` subdomains only, optional path prefix), `sourceApps`, `urlRegex`. Optional `transform` script per rule, plus `globalTransform` before all rules.
- **With a coding agent:** ask it for the change in plain words ("Slack links → my work Chrome"). It follows
  [configure-pointsman](.claude/skills/configure-pointsman/SKILL.md): looks up real profile and app ids, tests the rule, backs up your config, then applies it.
- **Order:** unwrap redirect wrappers → strip tracking → global script → Fn → first matching rule → built-in app routes → primary (with optional HTTPS upgrade).

## URL scheme

```bash
open 'pointsman:open?url=https%3A%2F%2Fexample.com&app=com.google.Chrome&profile=Profile%208'
```

`url=` (repeatable), `prompt`, `app=<bundle id>` (or `privateBrowser:<bundle id>`), `profile=<profile dir>`, `background`.
Also `pointsman:settings` (optionally `?tab=rules`) and `pointsman:grant-profiles`.

## Project

- `Sources/PointsmanCore`: pure routing (rules, unwrapping, tracking, transforms), no AppKit, fully unit-tested.
- `Sources/PointsmanApp`: menu-bar app, picker, Settings, History, launcher.
- `Sources/pmprobe`: experiment and benchmark CLI. `Sources/Sink`: test receiver app.
- `Extensions/Chrome`: browser extension that sends links from inside Chrome to Pointsman (native messaging).
- [AGENTS.md](AGENTS.md): install, develop and verify instructions for coding agents.
- `.claude/skills/verify-pointsman`: drives an isolated verification build end to end and keeps proof.

Docs: [FEATURES.md](docs/FEATURES.md) (feature-by-feature status) · [EXPERIMENTS.md](docs/EXPERIMENTS.md) (measurements behind the design)

## License

MIT. See [LICENSE](LICENSE).
