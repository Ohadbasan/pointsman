---
name: configure-pointsman
description: Change how Pointsman routes links for the user — add, edit, reorder or remove rules ("Slack links → my work Chrome", "GitHub in Firefox"), set the normal-click or Fn+click browser, turn built-in Zoom/Teams/Figma/Meet routes or link cleaning on or off. Use when the user asks for any routing change or asks why a link opened where it did. Edits the user's live config.json safely; not for changing Pointsman's code.
---

# Configure Pointsman

Pointsman's whole configuration is one JSON file the running app reloads within a second:
`~/Library/Application Support/Pointsman/config.json`. It is the user's own data, so never write it directly.
Work on a draft, prove the draft routes the way the user asked, then apply it with the helper, which lints,
backs up and swaps it in atomically.

Helper: `.claude/skills/configure-pointsman/bin/pmconfig` (below as `pmconfig`). It needs `build/pmprobe`
(run `make app` once if missing; it falls back to `swift run`, which is slow the first time).

## Steps

1. **Read the current state.** `pmconfig show` prints the normal-click destination, the Fn+click destination,
   options, and the rules in order. Rules are first-match-wins, so a new rule's position matters.
2. **Resolve the user's words to ids.** Never guess them.
   - Apps: `pmconfig app slack` → `com.tinyspeck.slackmacgap`. Use the real app, not an updater or helper it also lists.
   - Browser profiles: `pmconfig profiles` → `bundleID  profileID  name  email`. A profile destination takes the
     **profileID** (`Profile 8`; for Firefox/Zen the profile directory, `Profiles/abcd1234.work`), never the display name. "My work profile" usually means
     the one whose name or email is the work domain; if two could fit, ask the user.
3. **Draft.** `pmconfig draft "$SCRATCH/draft.json"`, then edit that file (format below). Keep existing rules and
   unrelated keys untouched. Put specific rules before general ones.
4. **Prove it.** For each thing the user asked, run a link that should match and one that shouldn't:
   `pmconfig check draft.json <url> [sourceBundleID] [fn]` prints lint errors/warnings, then
   `<destination>  <cleaned url>  <trace>` from the real router. The trace names the rule that won (`rule:<name>`),
   or `primary`, `builtin:zoom`, `modifier:fn`. Also check that a link one of the existing rules handled still goes
   to the same place.
5. **Apply.** `pmconfig apply draft.json`. It refuses on lint errors, saves `config.json.bak-<time>`, replaces the file
   atomically and fails if the running app logs `config-invalid`. Tell the user what changed and where the backup is.

Undo: `cp "<backup path>" ~/Library/Application\ Support/Pointsman/config.json`.

## Format

```json
{
  "primary": { "type": "browser", "bundleID": "com.google.Chrome" },
  "alternative": { "type": "prompt" },
  "rules": [
    { "name": "Slack → work Chrome", "sourceApps": ["com.tinyspeck.slackmacgap"],
      "destination": { "type": "profile", "bundleID": "com.google.Chrome", "profile": "Profile 8" } },
    { "name": "Org GitHub in Firefox", "hosts": ["github.com/acme"],
      "destination": { "type": "browser", "bundleID": "org.mozilla.firefox" } }
  ]
}
```

- `primary`: where a normal click goes when no rule matches. `alternative`: where Fn+click goes (usually `prompt`, the picker).
- **Destinations:** `{"type":"browser","bundleID"}`, `{"type":"profile","bundleID","profile"}` (Chromium browsers and
  Firefox/Zen), `{"type":"private","bundleID"}`, `{"type":"app","bundleID"}`, `{"type":"shortcut","name"}` (a Shortcuts
  shortcut), `{"type":"copy"}`, `{"type":"prompt"}`.
- **Rule matchers**, all given must match, any entry within one may match:
  - `hosts`: `"figma.com"` = that domain and its subdomains; `"*.corp.example"` = subdomains only;
    `"github.com/acme"` = domain plus path prefix. Bare domains: no `https://`, no `www.`.
  - `sourceApps`: bundle ids of the app the link was clicked in. Links clicked inside Chrome only reach Pointsman via
    the extension (Option+click), and then the source is the browser's own id.
  - `urlRegex`: case-insensitive regex on the full URL. Prefer `hosts` when it can express the rule.
- Optional per rule: `"enabled": false`, `"transform"` (JavaScript `function transform(url) { return url }`).
- **Options:** `unwrapRedirects`, `stripTracking`, `expandShortURLs` (network lookups; off by default), `forceHTTPS`,
  `builtInAppRoutes` plus `disabledAppRoutes` (`zoom`, `teams`, `figma`, `meet`), `keepHistory`, `globalTransform`.
- Routing order: unwrap → strip tracking → global transform → Fn → first matching rule → built-in app routes → primary.
- The app may rewrite the file in its own key order after reloading, and adds `id`s to rules. That is expected.

## Gotchas

- A rule with no `hosts`, `sourceApps` or `urlRegex` never matches; a misspelled key (`host`) is silently ignored.
  `check` flags both.
- Fn+click overrides every rule, by design. Don't add rules to change what Fn does; change `alternative`.
- "Why did this link open there?" Run `pmconfig check <live config path> <url> [source app]` on the live file, and read
  the last lines of `~/Library/Logs/Pointsman/events.jsonl` (each routed link logs its destination and trace).
- If `profiles` prints "can't read … Local State", this terminal lacks access to the browser's folder: ask the user
  for the profile, or have them check Chrome's profile menu. The app itself has its own grant.
- Don't restart Pointsman to apply changes; it reloads the file itself.
- To test without touching the user's config, point the helper at an isolated verify run:
  `PMCONFIG_FILE=<pmverify data dir>/config.json pmconfig apply …` (see the verify-pointsman skill).
