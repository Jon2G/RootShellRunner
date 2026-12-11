#!/system/bin/sh
# RootShellRunner uninstall script
# Removes persistent data on full uninstall unless .keep_data is present.
# Note: Module updates do NOT invoke uninstall.sh, so snippets survive upgrades.

DATA_DIR="/data/adb/rootshellrunner"

if [ -d "$DATA_DIR" ] && [ ! -f "$DATA_DIR/.keep_data" ]; then
  rm -rf "$DATA_DIR"
fi
