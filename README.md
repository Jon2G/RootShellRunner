# RootShellRunner

A **Magisk / KernelSU / APatch** root module for running root shell commands on demand via WebUI, with saved snippets and optional sequential run-on-boot execution.

## Features

- **Root-Only Execution**: Runs commands directly with root privileges through the KernelSU/Magisk WebUI `ksu.exec` bridge (and on boot via `service.sh`).
- **WebUI Console (`webroot/index.html`)**:
  - Command input with live `stdout`, `stderr`, exit code, and execution duration.
  - Graceful fallback warning when the `ksu.exec` bridge is unavailable (e.g., opened in a standard browser).
  - Automatic stripping of `adb shell` / `shell` prefixes at any command position (while preserving quoted strings and arguments), with the executed normalized command shown in output.
  - Destructive command confirmation modal (`rm -rf`, `dd`, `mkfs`, `reboot`, `poweroff`, raw `/dev/block` writes, etc.) before running or enabling on boot.
  - Built-in boot log viewer (`/data/adb/rootshellrunner/boot.log`).
- **Persistent Saved Snippets**:
  - Save snippets with a **name**, **command**, and **run-on-boot** toggle.
  - Stored outside the module directory at `/data/adb/rootshellrunner/snippets.json` so saved snippets survive module upgrades.
- **Safe On-Boot Execution (`service.sh`)**:
  - Waits for `sys.boot_completed=1`.
  - Runs only boot-enabled snippets sequentially with a per-snippet timeout (default `30s`).
  - Logs timestamps, commands, exit codes, `stdout`, and `stderr` to `/data/adb/rootshellrunner/boot.log`.

## Requirements

- Rooted Android device running **KernelSU**, **KernelSU Next**, **APatch**, or **Magisk (v20.4+)**.
- A WebUI host app to open `webroot/index.html`:
  - **KernelSU / KernelSU Next / APatch**: Built-in WebUI support (Modules → RootShellRunner → Open).
  - **Magisk**: Use [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone) or Magisk WebUIX / MMRL.

## Installation & Updates

1. Download or build `dist/RootShellRunner-v0.1.1.zip`.
2. Flash the zip in KernelSU Manager, APatch, or Magisk Manager.
3. Reboot your device.
4. Open the **RootShellRunner** WebUI from your root manager (or WebUI companion app).

### Persistence & Uninstall

- **Updates**: Saved snippets at `/data/adb/rootshellrunner/snippets.json` live outside `/data/adb/modules/rootshellrunner` and are preserved automatically across module updates.
- **Uninstall**: Uninstalling the module runs `uninstall.sh`, which removes `/data/adb/rootshellrunner`. To keep your saved snippets across a full uninstall, create `/data/adb/rootshellrunner/.keep_data` before uninstalling.

## Example Snippets (Reference Only — Not Auto-Run)

The following Android 12+ phantom process limit tweaks are included in the WebUI help section as copy/load examples only. They are **never** pre-saved or executed automatically:

```sh
device_config set_sync_disabled_for_tests persistent
device_config put activity_manager max_phantom_processes 2147483647
settings put global settings_enable_monitor_phantom_procs false
```

If you paste commands containing `adb shell ` or bare `shell ` prefixes at command positions (for example, `adb shell settings put global settings_enable_monitor_phantom_procs false` or inside a `for ...; do shell pm grant ...; done` loop), RootShellRunner automatically strips those prefixes without touching quoted strings or arguments.

## Building from Source

```bash
chmod +x build.sh
./build.sh
```

This validates the module layout and creates:

```text
dist/RootShellRunner-v0.1.1.zip
```

## Module Layout

```text
.
├── META-INF/com/google/android/
│   ├── update-binary
│   └── updater-script
├── module.prop
├── customize.sh
├── service.sh
├── uninstall.sh
├── webroot/
│   └── index.html
├── build.sh
├── CHANGELOG.md
└── README.md
```

## Security Notice

Commands executed through RootShellRunner run as `root` (`uid=0`). Always inspect commands before running them or enabling **Run on boot**, especially destructive commands that could wipe data or cause a bootloop.
