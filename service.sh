#!/system/bin/sh
# RootShellRunner boot service script (late_start service mode)
# Waits for sys.boot_completed=1, then executes boot-enabled snippets from
# /data/adb/rootshellrunner/snippets.json sequentially with a timeout and logs
# results to /data/adb/rootshellrunner/boot.log.

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/system/xbin:/vendor/bin:${PATH:-/bin:/usr/bin}"

DATA_DIR="${RSR_DATA_DIR:-/data/adb/rootshellrunner}"
SNIPPETS_FILE="$DATA_DIR/snippets.json"
BOOT_LOG="$DATA_DIR/boot.log"
TIMEOUT_SEC="${RSR_TIMEOUT_SEC:-30}"
BOOT_WAIT_MAX="${RSR_BOOT_WAIT_MAX:-300}"
SKIP_BOOT_WAIT="${RSR_SKIP_BOOT_WAIT:-0}"
MAX_LOG_BYTES=262144

# Ensure persistent directory exists
mkdir -p "$DATA_DIR" 2>/dev/null
chmod 0700 "$DATA_DIR" 2>/dev/null

# Rotate boot.log if it exceeds MAX_LOG_BYTES
if [ -f "$BOOT_LOG" ]; then
  log_size=$(wc -c < "$BOOT_LOG" 2>/dev/null | tr -d ' \t\r\n')
  case "$log_size" in
    ''|*[!0-9]*) log_size=0 ;;
  esac
  if [ "$log_size" -ge "$MAX_LOG_BYTES" ]; then
    mv -f "$BOOT_LOG" "${BOOT_LOG}.prev" 2>/dev/null
  fi
fi

log_line() {
  ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "0000-00-00 00:00:00")
  printf '[%s] %s\n' "$ts" "$1" >> "$BOOT_LOG"
}

# Pick an awk binary (system awk or root manager BusyBox awk)
AWK_CMD=""
if command -v awk >/dev/null 2>&1; then
  AWK_CMD="awk"
elif [ -x /data/adb/ksu/bin/busybox ]; then
  AWK_CMD="/data/adb/ksu/bin/busybox awk"
elif [ -x /data/adb/ap/bin/busybox ]; then
  AWK_CMD="/data/adb/ap/bin/busybox awk"
elif [ -x /data/adb/magisk/busybox ]; then
  AWK_CMD="/data/adb/magisk/busybox awk"
fi

# Pick shell binary for running snippets
EXEC_SH="/system/bin/sh"
if [ ! -x "$EXEC_SH" ]; then
  EXEC_SH="$(command -v sh 2>/dev/null || echo /bin/sh)"
fi

# Detect available timeout implementation
TIMEOUT_MODE="watchdog"
TIMEOUT_BIN=""
for candidate in \
  "$(command -v timeout 2>/dev/null)" \
  "/data/adb/ksu/bin/busybox" \
  "/data/adb/ap/bin/busybox" \
  "/data/adb/magisk/busybox"
do
  [ -n "$candidate" ] && [ -x "$candidate" ] || continue
  case "$candidate" in
    */busybox)
      if "$candidate" timeout 1 true >/dev/null 2>&1; then
        TIMEOUT_MODE="bb_posix"
        TIMEOUT_BIN="$candidate"
        break
      elif "$candidate" timeout -t 1 true >/dev/null 2>&1; then
        TIMEOUT_MODE="bb_flag"
        TIMEOUT_BIN="$candidate"
        break
      fi
      ;;
    *)
      if "$candidate" 1 true >/dev/null 2>&1; then
        TIMEOUT_MODE="posix"
        TIMEOUT_BIN="$candidate"
        break
      elif "$candidate" -t 1 true >/dev/null 2>&1; then
        TIMEOUT_MODE="flag"
        TIMEOUT_BIN="$candidate"
        break
      fi
      ;;
  esac
done

run_with_timeout() {
  _script="$1"
  _out="$2"
  _err="$3"
  _rc=0

  case "$TIMEOUT_MODE" in
    posix)
      "$TIMEOUT_BIN" "$TIMEOUT_SEC" "$EXEC_SH" "$_script" >"$_out" 2>"$_err"
      _rc=$?
      ;;
    flag)
      "$TIMEOUT_BIN" -t "$TIMEOUT_SEC" "$EXEC_SH" "$_script" >"$_out" 2>"$_err"
      _rc=$?
      ;;
    bb_posix)
      "$TIMEOUT_BIN" timeout "$TIMEOUT_SEC" "$EXEC_SH" "$_script" >"$_out" 2>"$_err"
      _rc=$?
      ;;
    bb_flag)
      "$TIMEOUT_BIN" timeout -t "$TIMEOUT_SEC" "$EXEC_SH" "$_script" >"$_out" 2>"$_err"
      _rc=$?
      ;;
    *)
      # Pure POSIX shell fallback watchdog
      _marker="$RUN_DIR/timed_out"
      rm -f "$_marker"
      "$EXEC_SH" "$_script" >"$_out" 2>"$_err" &
      _child=$!
      (
        sleep "$TIMEOUT_SEC"
        if kill -0 "$_child" 2>/dev/null; then
          : > "$_marker"
          kill -TERM "$_child" 2>/dev/null
          sleep 2
          kill -KILL "$_child" 2>/dev/null
        fi
      ) &
      _watcher=$!
      wait "$_child" 2>/dev/null
      _rc=$?
      kill "$_watcher" 2>/dev/null
      wait "$_watcher" 2>/dev/null
      if [ -f "$_marker" ]; then
        _rc=124
        rm -f "$_marker"
      fi
      ;;
  esac

  return "$_rc"
}

log_line "=== RootShellRunner boot service started (timeout=${TIMEOUT_SEC}s) ==="

# Wait for Android boot completion
if [ "$SKIP_BOOT_WAIT" != "1" ]; then
  waited=0
  while [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" != "1" ]; do
    if [ "$waited" -ge "$BOOT_WAIT_MAX" ]; then
      log_line "WARN: Timed out waiting for sys.boot_completed=1 after ${waited}s; proceeding anyway."
      break
    fi
    sleep 2
    waited=$((waited + 2))
  done
  if [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" = "1" ]; then
    log_line "sys.boot_completed=1 detected (waited ${waited}s)."
  fi
else
  log_line "Boot wait skipped (RSR_SKIP_BOOT_WAIT=1)."
fi

if [ ! -f "$SNIPPETS_FILE" ]; then
  log_line "No snippets file at $SNIPPETS_FILE; nothing to run."
  log_line "=== RootShellRunner boot service finished ==="
  exit 0
fi

if [ -z "$AWK_CMD" ]; then
  log_line "ERROR: No awk binary found; cannot parse $SNIPPETS_FILE."
  log_line "=== RootShellRunner boot service finished ==="
  exit 1
fi

RUN_DIR="$DATA_DIR/.boot_run.$$"
mkdir -p "$RUN_DIR" || {
  log_line "ERROR: Failed to create temporary run directory $RUN_DIR."
  exit 1
}
chmod 0700 "$RUN_DIR" 2>/dev/null
trap 'rm -rf "$RUN_DIR"' EXIT INT TERM

MANIFEST="$RUN_DIR/manifest.tsv"
PARSE_ERR="$RUN_DIR/parse.err"

# Parse snippets.json with a strict POSIX awk JSON parser.
# Extracts only snippets where run_on_boot (or runOnBoot) is true,
# writes each unescaped command to $RUN_DIR/cmd_<idx>.sh, and writes
# "<idx>\t<name>" lines to $MANIFEST.
# shellcheck disable=SC2086
$AWK_CMD -v outdir="$RUN_DIR" '
function skip_ws() {
  while (pos <= len) {
    c = substr(src, pos, 1)
    if (c == " " || c == "\t" || c == "\r" || c == "\n") pos++
    else break
  }
}

function hex_val(ch,    idx) {
  idx = index("0123456789abcdef", tolower(ch))
  return idx > 0 ? idx - 1 : -1
}

function parse_string(    res, c, esc, h1, h2, h3, h4, code) {
  if (substr(src, pos, 1) != "\"") {
    parse_error = "Expected string at offset " pos
    return ""
  }
  pos++
  res = ""
  while (pos <= len) {
    c = substr(src, pos, 1)
    pos++
    if (c == "\"") {
      return res
    }
    if (c == "\\") {
      if (pos > len) {
        parse_error = "Unterminated escape in string"
        return ""
      }
      esc = substr(src, pos, 1)
      pos++
      if (esc == "\"" || esc == "\\" || esc == "/") res = res esc
      else if (esc == "n") res = res "\n"
      else if (esc == "r") res = res "\r"
      else if (esc == "t") res = res "\t"
      else if (esc == "b") res = res "\b"
      else if (esc == "f") res = res "\f"
      else if (esc == "u" && pos + 3 <= len) {
        h1 = hex_val(substr(src, pos, 1))
        h2 = hex_val(substr(src, pos + 1, 1))
        h3 = hex_val(substr(src, pos + 2, 1))
        h4 = hex_val(substr(src, pos + 3, 1))
        pos += 4
        if (h1 >= 0 && h2 >= 0 && h3 >= 0 && h4 >= 0) {
          code = ((h1 * 16 + h2) * 16 + h3) * 16 + h4
          if (code > 0 && code < 128) res = res sprintf("%c", code)
        }
      } else {
        res = res esc
      }
    } else {
      res = res c
    }
  }
  parse_error = "Unterminated string literal"
  return ""
}

function parse_primitive(    start, c, tok) {
  start = pos
  while (pos <= len) {
    c = substr(src, pos, 1)
    if (c == "," || c == "}" || c == "]" || c == " " || c == "\t" || c == "\r" || c == "\n") break
    pos++
  }
  tok = substr(src, start, pos - start)
  if (tok == "") parse_error = "Unexpected token at offset " pos
  return tok
}

function skip_value(    c) {
  skip_ws()
  if (pos > len) {
    parse_error = "Unexpected EOF while parsing value"
    return ""
  }
  c = substr(src, pos, 1)
  if (c == "\"") {
    return parse_string()
  } else if (c == "{") {
    pos++
    skip_ws()
    if (substr(src, pos, 1) == "}") { pos++; return "" }
    while (pos <= len && parse_error == "") {
      skip_ws()
      parse_string()
      if (parse_error != "") return ""
      skip_ws()
      if (substr(src, pos, 1) != ":") { parse_error = "Expected : at offset " pos; return "" }
      pos++
      skip_value()
      if (parse_error != "") return ""
      skip_ws()
      c = substr(src, pos, 1)
      if (c == ",") { pos++ }
      else if (c == "}") { pos++; return "" }
      else { parse_error = "Expected , or } at offset " pos; return "" }
    }
  } else if (c == "[") {
    pos++
    skip_ws()
    if (substr(src, pos, 1) == "]") { pos++; return "" }
    while (pos <= len && parse_error == "") {
      skip_value()
      if (parse_error != "") return ""
      skip_ws()
      c = substr(src, pos, 1)
      if (c == ",") { pos++ }
      else if (c == "]") { pos++; return "" }
      else { parse_error = "Expected , or ] at offset " pos; return "" }
    }
  } else {
    return parse_primitive()
  }
  return ""
}

function strip_adb_shell(cmd,    n, i, lines, line, out) {
  n = split(cmd, lines, "\n")
  out = ""
  for (i = 1; i <= n; i++) {
    line = lines[i]
    sub(/^[ \t]*[Aa][Dd][Bb][ \t]+[Ss][Hh][Ee][Ll][Ll][ \t]+/, "", line)
    out = out (i > 1 ? "\n" : "") line
  }
  return out
}

function trim_ws(s) {
  sub(/^[ \t\r\n]+/, "", s)
  sub(/[ \t\r\n]+$/, "", s)
  return s
}

function parse_snippet_obj(    c, key, val, s_name, s_cmd, s_boot, cmd_clean, clean_name, fname) {
  if (substr(src, pos, 1) != "{") {
    parse_error = "Expected { at offset " pos
    return
  }
  pos++
  s_name = ""
  s_cmd = ""
  s_boot = 0
  skip_ws()
  if (substr(src, pos, 1) == "}") {
    pos++
    return
  }
  while (pos <= len && parse_error == "") {
    skip_ws()
    key = parse_string()
    if (parse_error != "") return
    skip_ws()
    if (substr(src, pos, 1) != ":") {
      parse_error = "Expected : after key at offset " pos
      return
    }
    pos++
    skip_ws()
    c = substr(src, pos, 1)
    if (key == "name" && c == "\"") {
      s_name = parse_string()
    } else if (key == "command" && c == "\"") {
      s_cmd = parse_string()
    } else if (key == "run_on_boot" || key == "runOnBoot") {
      val = (c == "\"") ? parse_string() : parse_primitive()
      if (val == "true" || val == "1") s_boot = 1
      else s_boot = 0
    } else {
      skip_value()
    }
    if (parse_error != "") return
    skip_ws()
    c = substr(src, pos, 1)
    if (c == ",") {
      pos++
    } else if (c == "}") {
      pos++
      break
    } else {
      parse_error = "Expected , or } in snippet object at offset " pos
      return
    }
  }
  if (s_boot) {
    cmd_clean = trim_ws(strip_adb_shell(s_cmd))
    if (cmd_clean != "") {
      boot_count++
      fname = outdir "/cmd_" boot_count ".sh"
      printf "%s\n", cmd_clean > fname
      close(fname)
      clean_name = s_name
      gsub(/[\t\r\n]+/, " ", clean_name)
      clean_name = trim_ws(clean_name)
      if (clean_name == "") clean_name = "Snippet #" boot_count
      printf "%d\t%s\n", boot_count, clean_name
    }
  }
}

{
  src = src (NR > 1 ? "\n" : "") $0
}

END {
  len = length(src)
  pos = 1
  parse_error = ""
  boot_count = 0
  skip_ws()
  if (pos > len) exit 0
  if (substr(src, pos, 1) != "[") {
    print "Root JSON value must be an array" > "/dev/stderr"
    exit 2
  }
  pos++
  skip_ws()
  if (substr(src, pos, 1) == "]") {
    exit 0
  }
  while (pos <= len && parse_error == "") {
    skip_ws()
    if (substr(src, pos, 1) == "{") {
      parse_snippet_obj()
    } else {
      skip_value()
    }
    if (parse_error != "") break
    skip_ws()
    c = substr(src, pos, 1)
    if (c == ",") {
      pos++
    } else if (c == "]") {
      pos++
      break
    } else {
      parse_error = "Expected , or ] in root array at offset " pos
      break
    }
  }
  if (parse_error != "") {
    print "JSON parse error: " parse_error > "/dev/stderr"
    exit 2
  }
}
' "$SNIPPETS_FILE" >"$MANIFEST" 2>"$PARSE_ERR"
parse_rc=$?

if [ "$parse_rc" -ne 0 ]; then
  err_msg=$(cat "$PARSE_ERR" 2>/dev/null)
  log_line "ERROR: Failed to parse $SNIPPETS_FILE: ${err_msg:-unknown error}"
  log_line "=== RootShellRunner boot service finished with errors ==="
  exit 0
fi

if [ ! -s "$MANIFEST" ]; then
  log_line "No boot-enabled snippets found in $SNIPPETS_FILE."
  log_line "=== RootShellRunner boot service finished ==="
  exit 0
fi

total=0
succeeded=0
failed=0
OUT_TMP="$RUN_DIR/stdout.tmp"
ERR_TMP="$RUN_DIR/stderr.tmp"

while IFS='	' read -r idx name; do
  [ -n "$idx" ] || continue
  cmd_file="$RUN_DIR/cmd_${idx}.sh"
  [ -f "$cmd_file" ] || continue

  total=$((total + 1))
  cmd_preview=$($AWK_CMD '{ printf "%s%s", (NR > 1 ? "; " : ""), $0 }' "$cmd_file")
  log_line "--- Running boot snippet #${idx}: ${name} ---"
  log_line "Command: ${cmd_preview}"

  : > "$OUT_TMP"
  : > "$ERR_TMP"
  run_with_timeout "$cmd_file" "$OUT_TMP" "$ERR_TMP"
  rc=$?

  if [ "$rc" -eq 0 ]; then
    succeeded=$((succeeded + 1))
    log_line "Exit code: 0 (OK)"
  elif [ "$rc" -eq 124 ] || [ "$rc" -eq 143 ]; then
    failed=$((failed + 1))
    log_line "Exit code: ${rc} (TIMED OUT after ${TIMEOUT_SEC}s)"
  else
    failed=$((failed + 1))
    log_line "Exit code: ${rc} (FAILED)"
  fi

  if [ -s "$OUT_TMP" ]; then
    log_line "stdout:"
    sed 's/^/  | /' "$OUT_TMP" >> "$BOOT_LOG"
  fi
  if [ -s "$ERR_TMP" ]; then
    log_line "stderr:"
    sed 's/^/  ! /' "$ERR_TMP" >> "$BOOT_LOG"
  fi
done < "$MANIFEST"

log_line "Completed ${total} boot-enabled snippet(s): ${succeeded} succeeded, ${failed} failed."
log_line "=== RootShellRunner boot service finished ==="
exit 0
