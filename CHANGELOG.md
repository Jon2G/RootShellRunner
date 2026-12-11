# Changelog

All notable changes to RootShellRunner will be documented in this file.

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
