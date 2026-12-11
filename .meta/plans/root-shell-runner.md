# RootShellRunner plan

## Scope (agreed Dec 10, 2026)
- Shell commands only, run with root.
- On demand, plus optional on-boot execution per command.
- WebUI: command input with output, plus saved snippets.
- Strip leading `adb shell ` automatically.

## Design
- WebUI exec via KernelSU/Magisk bridge; show stdout/stderr/exit code.
- Snippets persisted outside module dir; each has name, command, run-on-boot toggle.
- service.sh waits for boot_completed, runs boot-enabled snippets sequentially with timeout, logs results.
- Safety: confirm before destructive-looking commands.

## Example commands
```sh
device_config set_sync_disabled_for_tests persistent
device_config put activity_manager max_phantom_processes 2147483647
settings put global settings_enable_monitor_phantom_procs false
```

## Done when
- Flashable zip installs on Magisk and KernelSU Next.
- Run-now shows output; snippets survive reboot/update; boot snippets run after boot_completed.
