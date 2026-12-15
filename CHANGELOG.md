# Changelog

All notable changes to RootShellRunner will be documented in this file.

## [v0.1.1] - 2026-12-15

### Changed
- Extended `stripAdbShellPrefix()` in `webroot/index.html` from a line-start regex to a single quote-aware left-to-right scan that strips `adb shell` (including `-d`, `-e`, and `-s <serial>`) and bare `shell` prefixes at any shell command position (start of input/line, after `;`, `&&`, `||`, `|`, `&`, `(`, `{`, shell control keywords such as `do`/`then`/`else`/`elif`/`if`/`while`/`until`/`!`/`time`, and inside `$(...)` / backticks) while leaving quoted strings and argument-position occurrences untouched (#3).
- Updated input/snippet prefix-stripping hint strings so they reflect stripping in any command position rather than only leading prefixes.

### Added
- Displayed the executed (normalized) command in the runner output box (with a `normalized` indicator when prefixes were stripped) and included it in **Copy Output** so users always see what actually ran (#3).
- Added unit and UI test suite in `tests/normalizer.test.js`.

## [v0.1.0] - 2026-12-10

### Added
- Initial Magisk/KernelSU module scaffold (`module.prop`, `META-INF`, `customize.sh`, `service.sh`, `uninstall.sh`).
- Self-contained WebUI (`webroot/index.html`) using the KernelSU/Magisk WebUI `ksu.exec` callback bridge with graceful fallback messaging when the bridge is unavailable.
- On-demand root command runner displaying `stdout`, `stderr`, exit code, and execution time.
- Automatic stripping of leading `adb shell ` prefixes in both the command runner and snippet editor.
- Saved snippets (name, command, run-on-boot toggle) persisted outside the module directory at `/data/adb/rootshellrunner/snippets.json`.
- Boot runner (`service.sh`) that waits for `sys.boot_completed=1`, parses `snippets.json` with a POSIX `awk` JSON parser, executes boot-enabled snippets sequentially with a timeout, and logs results to `/data/adb/rootshellrunner/boot.log`.
- Confirmation modal for destructive-looking commands (`rm -rf`, `dd`, `mkfs`, `reboot`, `poweroff`, etc.) before execution or enabling run-on-boot.
- In-UI boot log viewer and help-only example snippets (phantom process tweaks, never auto-run).
- Build script (`build.sh`) producing `dist/RootShellRunner-v0.1.0.zip`.
