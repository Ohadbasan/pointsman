# Routing rules and link cleaning

A clicked link is cleaned (redirect wrappers resolved, tracking parameters removed, optional global script) and sent to the first matching rule's destination; with no match it goes to the primary destination, upgraded to HTTPS when that option is on.

## Sub-features

- `rule-host` matches a domain and its subdomains, not lookalikes.
- `rule-path` matches a domain plus path prefix on a segment boundary.
- `rule-source` matches the app the link was clicked in.
- `rule-order` first enabled match wins; disabled rules are skipped.
- `clean-tracking` removes `utm_*`, `fbclid`, `gclid` and similar, keeping other params and the fragment.
- `clean-unwrap` resolves SafeLinks, Google `/url`, Slack, Facebook, Proofpoint wrappers before rules match.
- `force-https` upgrades `http://` links no rule handles, except local addresses.
- `script-global` / `script-rule` JavaScript transforms; a failing script leaves the URL unchanged and logs the error.

## How to get to it (user POV)

- Click a link in any app while Pointsman is the default browser.
- Create rules in Settings › Rules, or ⌘-click a browser in the picker.
- Toggle cleaning in Settings › Extras; scripts in Settings › Advanced and the rule editor.

## Driving it with pmverify

Preconditions:

- Baseline from the README; Sink is running or will be launched by the first send.

- **Apply rules.** Write this to `$TMPDIR/rules.json` and run `pmverify config $TMPDIR/rules.json`. Output `config applied`.
  ```json
  { "primary": {"type":"app","bundleID":"dev.pointsman.Sink"}, "alternative": {"type":"prompt"},
    "builtInAppRoutes": false, "forceHTTPS": true,
    "globalTransform": "function transform(u){ var m=u.match(/[?&]target=([^&]+)/); return m?decodeURIComponent(m[1]):u }",
    "rules": [
      {"name":"shop","hosts":["shop.example"],"destination":{"type":"app","bundleID":"dev.pointsman.Sink"}},
      {"name":"org github","hosts":["github.com/acme"],"destination":{"type":"app","bundleID":"dev.pointsman.Sink"}},
      {"name":"disabled","enabled":false,"hosts":["example.org"],"destination":{"type":"prompt"}}
    ] }
  ```
- **rule-host.** `T=$(pmverify token host); pmverify send "https://app.shop.example/x?lr=$T"`. Event trace ends `rule:shop`; `pmverify sink "$T"` shows the URL. Then `pmverify send "https://notshop.example/?lr=$T-b"`: trace ends `https`/`primary`, not `rule:shop`.
- **rule-path.** `pmverify send "https://github.com/acme/app?lr=$T-p"` → `rule:org github`; `https://github.com/acme-fork/x?lr=$T-q` → `primary`.
- **rule-order.** `pmverify send "https://example.org/?lr=$T-d"` → trace has no `rule:disabled`.
- **clean-tracking.** `pmverify send "https://example.com/p?id=5&utm_source=nl&fbclid=1&lr=$T-t#sec"`. Event `url` and the Sink line are `https://example.com/p?id=5&lr=…#sec`; trace has `strip:utm_source,fbclid`.
- **clean-unwrap.** `pmverify send "https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fapp.shop.example%2Fq%3Flr%3D$T-u&data=1"`. Trace starts `unwrap:safelinks` and ends `rule:shop`; Sink receives `https://app.shop.example/q?lr=…`.
- **force-https.** `pmverify send "http://example.com/?lr=$T-h"` → Sink receives `https://example.com/…`, trace has `https`. `pmverify send "http://localhost:9/?lr=$T-l"` → Sink receives `http://localhost:9/…` unchanged.
- **script-global.** `pmverify send "https://guard.example/?target=https%3A%2F%2Fapp.shop.example%2Fs%3Flr%3D$T-g"` → trace has `script:global:changed` then `rule:shop`; Sink receives `https://app.shop.example/s?lr=…`.
- **Proof.** `pmverify evidence`. Cite `events.jsonl` lines with each token and the matching `sink.jsonl` lines.

## Gotchas

- `rule-source` cannot be proven with `pmverify send`: the sender is `pmprobe`, a command-line tool, so `source.senderBundleID` is null and the app walks up to the terminal's app. Prove it with a human click in the source app (Slack verified once, see docs/EXPERIMENTS.md §1) or mark it not verified.
- The first send after launch may also launch Sink; the event still appears, Sink's line may take up to 1 s.
- A wrapper whose target is not http(s) (e.g. `javascript:`) is deliberately not followed.
- Config edits apply within 1 s; `pmverify config` already waits 1.5 s.
