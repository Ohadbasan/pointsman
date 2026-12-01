# Browser picker

The picker is a floating panel listing browsers and profiles (app icon, coloured profile badge, number/letter key) under the link's site, full URL and source app. Choosing an entry opens the link there; ⌘-choose also creates an "always open this site here" rule.

## Sub-features

- `picker-open` appears for Fn-clicks, an "Ask Every Time" primary, a rule whose destination is the picker, and `pointsman:open?…&prompt`.
- `picker-contents` lists the shown browsers/profiles in Settings › Browsers order, primary browser first by default.
- `picker-screen` opens on the screen with the mouse.
- `picker-keys` 1–9 / letter keys / arrows + Return choose; Esc cancels.
- `picker-always` ⌘-click creates or updates a domain rule.
- `picker-copy-share` ⇧ or ⌘C copies; ⌥ reveals Copy and Share.
- `picker-background` ⌃-choose opens without activating the browser.

## How to get to it (user POV)

- Hold Fn (🌐) and click a link.
- Menu bar › Primary Browser › Ask Every Time, then click any link.
- A rule with "Open in: Ask Every Time".

## Driving it with pmverify

Preconditions:

- Baseline from the README. A display is attached and unlocked (screenshots need it).

- **Open via rule.** Config with a rule `{"name":"ask","hosts":["ask.example"],"destination":{"type":"prompt"}}`; `pmverify config`. Then `T=$(pmverify token pick); pmverify send "https://ask.example/a?lr=$T"`. The event has `"destination":"prompt"`, trace ends `rule:ask`, and `picker` lists the entry titles.
- **Open via URL scheme.** `pmverify send "pointsman:open?url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-s&prompt"` → event trace ends `forced-prompt`.
- **picker-contents.** Compare the event's `picker` array with Settings › Browsers order (seed: primary is Sink, so order is alphabetical by browser, profiles grouped).
- **Visual proof.** `pmverify windows` lists a window about 500×300 with an empty title (the panel). `pmverify shot picker` saves it. The image shows the domain, the full URL, `from <app>`, one tile per entry with key badges, and the hint row.
- **Close.** The picker closes when it loses focus; otherwise `pmverify cleanup` removes it with the instance.

## Gotchas

- `picker-keys`, `picker-always`, `picker-copy-share`, `picker-background` need real keyboard/mouse input. agent-desktop's headless `press` fails ("no verified focused element"). Only with the user's explicit OK: `agent-desktop press 2 --app "Pointsman Verify" --headed`, then prove with `pmverify events` (destination of the chosen entry) and, for ⌘, `pmverify evidence` showing the new rule in `config.json`. Otherwise report them as not verified.
- `picker-screen` depends on where the mouse is. Note the display in the report (`pmverify windows` gives coordinates; negative Y means a display above the main one).
- The verify build has no profile-folder grant of its own, so it may show "Google Chrome" instead of each profile. See profiles.md.
- `pmprobe send` triggers no Fn: Fn-opened pickers are human-only.
