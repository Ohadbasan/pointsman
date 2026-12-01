# URL scheme and multi-link open

`pointsman:open?…` lets any tool (terminal, scripts, other apps) open one or more links through Pointsman, optionally forcing a browser, profile, private window, or the picker.

## Sub-features

- `scheme-open` `url=` opens through normal routing (rules apply).
- `scheme-multi` repeated `url=` opens every link.
- `scheme-app` `app=<bundle id>` forces a destination and skips rules.
- `scheme-profile` `app=` + `profile=<profile dir>` forces a profile.
- `scheme-private` `app=privateBrowser:<bundle id>`.
- `scheme-prompt` `prompt` forces the picker.
- `scheme-control` `pointsman:settings`, `pointsman:grant-profiles`.

## How to get to it (user POV)

- `open 'pointsman:open?url=<percent-encoded URL>'` in a terminal, a script, or any app that opens URLs.

## Driving it with pmverify

Preconditions:

- Baseline from the README.

- **scheme-open.** `T=$(pmverify token sch); pmverify send "pointsman:open?url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-a"` → destination `app(dev.pointsman.Sink)`, trace ends `primary`; `pmverify sink "$T-a"`.
- **scheme-multi.** `pmverify send "pointsman:open?url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-m1&url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-m2"` → `pmverify sink "$T-m1"` and `pmverify sink "$T-m2"` both succeed; `pmverify history` has both URLs.
- **scheme-app.** With a rule sending `example.com` to the picker, `pmverify send "pointsman:open?url=https%3A%2F%2Fexample.com%2F%3Flr%3D$T-f&app=dev.pointsman.Sink"` → trace ends `forced`, destination Sink (the rule is bypassed).
- **scheme-prompt.** `…&prompt` → event destination `prompt`, trace `forced-prompt`; `pmverify windows` shows the panel.
- **scheme-control.** `pmverify send "pointsman:settings"` → `pmverify windows` lists `Pointsman Settings`. This command logs no routing event; use `pmverify windows` as the proof instead of `send`'s output (send will time out waiting for an event: expected).
- **Proof.** `pmverify evidence`; cite the events and Sink lines per token.

## Gotchas

- Percent-encode the inner URL completely (`%3A%2F%2F`, `%3F`, `%26`), otherwise its own `&` splits the parameters.
- `pointsman:settings` / `grant-profiles` produce no `url` event, so `pmverify send` exits non-zero after 5 s. Check windows instead.
- In the user's session `open 'pointsman:…'` goes to the main build. Always use `pmverify send` so the verify build receives it.
- `scheme-profile` and `scheme-private` open real browsers: same consent and proof as profiles.md.
