# Issue #3 — Strip `adb shell` / `shell` in any command position

Repo: Jon2G/RootShellRunner
Issue: https://github.com/Jon2G/RootShellRunner/issues/3

## Context

Follow-up to #2. A command copied from a guide failed verbatim:

```sh
for perm in BATTERY_STATS DUMP PACKAGE_USAGE_STATS INTERACT_ACROSS_USERS; do shell pm grant com.asksven.bbsreloaded android.permission.$perm; done
```

Removing the inner `shell` made it work. Today `stripAdbShellPrefix()` in
`webroot/index.html` only removes a leading `adb shell ` (with optional
`-d`, `-e`, or `-s <serial>`) at the start of each line. It does not handle
a bare `shell`, nor a prefix that appears mid-command.

## Scope

Extend the existing normalizer — do not add a second one. Every current
caller (run box, snippet save, auto-strip on paste/input) must get the new
behavior for free, and the "stripped" hint tag must still fire when anything
was removed.

Strip `adb shell ` (keeping the existing `-d` / `-e` / `-s <serial>` forms)
and bare `shell ` only when they sit in command position:

- start of input or start of a line
- after `;`, `&&`, `||`, `|`, `&`, `(`, `{`, or a newline
- after the keywords `do`, `then`, `else`, `elif`, `!`, or `time`
- inside `$( ... )` and backticks, which are also command positions

Never strip inside single or double quotes, and never strip when `shell`
is an argument rather than a command (e.g. `echo shell`, `grep shell file`,
`cmd package shell` must stay untouched — only command position counts).

## Approach

- Replace the per-line regex with a single left-to-right scan that tracks
  quote state (`'...'`, `"..."`, backslash escapes) and whether the next
  word is in command position. A plain global regex is not acceptable: it
  would rewrite quoted strings.
- When a prefix is found in command position, drop it and keep scanning the
  remainder as a command (so `adb shell shell pm ...` also normalizes).
- Preserve everything else byte-for-byte, including spacing, `$perm`
  expansions, and line breaks.
- Keep the return shape `{ text, changed }` so callers do not change.
- Update the two hint strings that say "leading `adb shell `" so they no
  longer claim only the leading prefix is stripped.
- Out of scope: heredoc bodies and `adb shell "quoted command"` unwrapping.
  Note them as known limitations in the code comment if they come up.

## Tests

Add cases next to wherever the normalizer is exercised (it is already
exported for testing at the bottom of `webroot/index.html`):

1. The #2 loop verbatim normalizes to the same loop without `shell`.
2. `adb shell pm list packages; adb shell settings get global x` strips both.
3. `echo "shell pm"` and `echo 'adb shell pm'` are unchanged.
4. `echo shell` and `grep shell /data/x` are unchanged (argument position).
5. `adb -s emulator-5554 shell id && shell id` strips both prefixes.
6. `x=$(shell id)` strips inside the substitution.
7. A plain command with no prefix is returned unchanged, `changed: false`.

## Done when

- The #2 loop pasted verbatim runs and grants the permissions.
- Quoted and argument-position occurrences are untouched (tests above pass).
- The stripped-hint tag shows when a mid-command prefix was removed.
- CHANGELOG updated and version bumped per the repo's release process.
- Verified on device before the issue is closed.
