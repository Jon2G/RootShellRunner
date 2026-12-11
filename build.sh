#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

if ! command -v zip >/dev/null 2>&1; then
  echo "Error: 'zip' command is required to build the module archive." >&2
  exit 1
fi

if [ ! -f "module.prop" ]; then
  echo "Error: module.prop not found in $ROOT_DIR" >&2
  exit 1
fi

read_prop() {
  awk -F'=' -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' module.prop | tr -d '\r'
}

MOD_ID="$(read_prop id)"
MOD_NAME="$(read_prop name)"
MOD_VERSION="$(read_prop version)"
MOD_VERSION_CODE="$(read_prop versionCode)"

if [ -z "$MOD_ID" ] || [ -z "$MOD_NAME" ] || [ -z "$MOD_VERSION" ]; then
  echo "Error: module.prop must define id, name, and version." >&2
  exit 1
fi

REQUIRED_FILES=(
  "module.prop"
  "customize.sh"
  "service.sh"
  "uninstall.sh"
  "webroot/index.html"
  "META-INF/com/google/android/update-binary"
  "META-INF/com/google/android/updater-script"
)

for f in "${REQUIRED_FILES[@]}"; do
  if [ ! -f "$f" ]; then
    echo "Error: Required module file missing: $f" >&2
    exit 1
  fi
done

# Ensure expected executable permissions before packaging
chmod 0755 "service.sh" "uninstall.sh" "META-INF/com/google/android/update-binary"
chmod 0644 "module.prop" "customize.sh" "META-INF/com/google/android/updater-script" "webroot/index.html"

DIST_DIR="$ROOT_DIR/dist"
OUT_ZIP="$DIST_DIR/${MOD_NAME}-${MOD_VERSION}.zip"

mkdir -p "$DIST_DIR"
rm -f "$OUT_ZIP"

zip -r -9 "$OUT_ZIP" \
  META-INF \
  module.prop \
  customize.sh \
  service.sh \
  uninstall.sh \
  webroot \
  -x "*.DS_Store" "*__MACOSX*"

zip -T "$OUT_ZIP" >/dev/null

echo "Built ${MOD_NAME} (${MOD_ID}) ${MOD_VERSION} (versionCode=${MOD_VERSION_CODE})"
echo "Archive: $OUT_ZIP"
ls -lh "$OUT_ZIP"
