# Browser profiles

Pointsman lists each Chrome and Firefox profile as its own destination (in the picker, menu, Settings and rules) and opens a link in exactly the chosen profile, without starting a second browser instance.

## Sub-features

- `profile-grant` one-time "Grant Access to Browser Profiles…" per browser folder (macOS protects each folder with `com.apple.macl`).
- `profile-list` all profiles appear once access is granted, with names from the browser.
- `profile-open-chrome` a link opens in the chosen Chrome profile.
- `profile-open-firefox` a link opens in the chosen Firefox profile, cold or already running.
- `profile-private` private/incognito window destination.

## How to get to it (user POV)

- Menu bar › Grant Access to Browser Profiles… (shown only while access is missing), or Settings › Browsers › Grant Access….
- Choose a profile in the picker, the menu, or a rule's "Open in".

## Driving it with pmverify

Preconditions:

- Baseline from the README. Google Chrome is installed with ≥2 profiles; note their directory names (`Default`, `Profile 3`, …) from Settings › Browsers or Chrome's `Local State`.
- The user accepts that a test tab opens in their real Chrome profile.

- **profile-open-chrome.** Config with rule `{"name":"p","hosts":["example.com/lrprofile"],"destination":{"type":"profile","bundleID":"com.google.Chrome","profile":"Profile 8"}}`; `pmverify config`. Then `T=$(pmverify token prof); pmverify send "https://example.com/lrprofile/?lr=$T"`. Event destination `profile(com.google.Chrome, Profile 8)`, no `error`. Then `pmverify chrome-history "Profile 8" "$T"` prints the URL, and `pmverify chrome-history "Default" "$T"` fails ("no URL…"), so it landed only in the chosen profile.
- **No duplicate instance.** `pgrep -f "Google Chrome.app/Contents/MacOS/Google Chrome$" | wc -l` is the same before and after.
- **profile-list.** `pmverify send "pointsman:open?url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-l&prompt"`. The event's `picker` contains `Google Chrome — <profile name>` entries. If it shows a plain `Google Chrome` entry instead, the verify build lacks the grant (see Gotchas).
- **profile-grant.** Human step: `pmverify send "pointsman:grant-profiles"` opens one panel per browser, already inside the browser's folder. The user clicks Grant Access in each. Then rerun profile-list.

## Gotchas

- Profile access is per app identity and per build signature: the verify build (`dev.pointsman.Pointsman.verify`) needs its own grant, and an ad-hoc rebuild can invalidate it. Without it, `profile-list` legitimately shows one entry per browser. Report that, do not count it as a failure of `profile-open-*` (opening needs no grant).
- Chrome writes History lazily; `chrome-history` polls for 15 s.
- Opening a profile goes through `open -na … --args --profile-directory=…`; the event's `error` field holds the `open` exit message if it fails.
- Never sandbox the app to "fix" profile listing: sandboxed builds can list profiles but cannot pass `--profile-directory` (docs/EXPERIMENTS.md §7).
- `profile-private` and Firefox are unverified in this map until someone runs them; Firefox journeys launch Firefox if it is closed. Quit it afterwards only if it was closed before.
