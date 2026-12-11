# RootShellRunner Magisk/KernelSU module customize.sh
# Sourced by the module installer; do not execute directly.

DATA_DIR="/data/adb/rootshellrunner"
SNIPPETS_FILE="$DATA_DIR/snippets.json"

ui_print "- Installing RootShellRunner v0.1.0"

# Create persistent storage outside the module directory so saved snippets survive updates
if [ ! -d "$DATA_DIR" ]; then
  mkdir -p "$DATA_DIR" || abort "! Failed to create $DATA_DIR"
  ui_print "- Created persistent data directory: $DATA_DIR"
else
  ui_print "- Found existing data directory: $DATA_DIR"
fi
chmod 0700 "$DATA_DIR"

if [ ! -f "$SNIPPETS_FILE" ]; then
  printf '[]\n' > "$SNIPPETS_FILE" || abort "! Failed to initialize $SNIPPETS_FILE"
  chmod 0600 "$SNIPPETS_FILE"
  ui_print "- Initialized empty snippets store: $SNIPPETS_FILE"
else
  chmod 0600 "$SNIPPETS_FILE"
  ui_print "- Preserved existing saved snippets: $SNIPPETS_FILE"
fi

# Set module file permissions
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644

ui_print "- Boot runner: $MODPATH/service.sh (logs to $DATA_DIR/boot.log)"
ui_print "- Open WebUI via KernelSU / APatch / KsuWebUIStandalone / Magisk WebUIX"
ui_print "- Installation complete!"
