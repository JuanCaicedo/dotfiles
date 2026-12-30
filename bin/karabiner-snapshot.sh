#!/usr/bin/env bash
#
# Capture Karabiner + HID state so a WEDGED snapshot can be diffed against a
# HEALTHY one. We spent a long time theorizing from the wreckage without ever
# recording what "working" looks like — this exists to stop doing that.
#
# Usage:  karabiner-snapshot.sh [label]     # label defaults to auto-detected state
#
# Snapshots land in ~/.local/state/karabiner-snapshots/. Diff two with:
#   diff ~/.local/state/karabiner-snapshots/*-wedged.txt \
#        ~/.local/state/karabiner-snapshots/*-healthy.txt
#
set -uo pipefail

LOG=/var/log/karabiner/core_service.log
DIR="$HOME/.local/state/karabiner-snapshots"
mkdir -p "$DIR"

# Auto-detect: is a physical keyboard grabbed as of the most recent event?
detect_state() {
  local last
  last=$(grep -E 'hid queue value monitor is (started \(grabbed\)|stopped)' "$LOG" 2>/dev/null | tail -1)
  case "$last" in
    *grabbed*) echo healthy ;;
    *stopped*) echo wedged ;;
    *)         echo unknown ;;
  esac
}

LABEL=${1:-$(detect_state)}
OUT="$DIR/$(date '+%Y%m%d-%H%M%S')-$LABEL.txt"

{
  echo "# karabiner snapshot — label=$LABEL  date=$(date '+%Y-%m-%d %H:%M:%S')"
  echo "# uptime: $(uptime)"
  echo

  echo "## processes (ELAPSED shows what was restarted recently)"
  ps -o pid,ppid,stat,etime,%cpu,comm -p "$(pgrep -d, -f -i karabiner 2>/dev/null)" 2>/dev/null \
    | sed 's|/Library.*/||'
  echo

  echo "## launchctl (user domain, pqrs)"
  launchctl list 2>/dev/null | grep -i pqrs
  echo
  echo "## launchd daemon jobs resolve?"
  for j in Karabiner-Core-Service Karabiner-VirtualHIDDevice-Daemon; do
    printf '%-38s ' "$j"
    launchctl print "system/org.pqrs.service.daemon.$j" >/dev/null 2>&1 && echo OK || echo MISSING
  done
  echo

  echo "## system extension"
  systemextensionsctl list 2>/dev/null | grep -i pqrs
  echo "dext pid: $(pgrep -f 'VirtualHIDDevice.dext' 2>/dev/null || echo NONE)"
  echo

  echo "## IOHIDInterface nodes (the layer IOHIDManager matches on)"
  echo "count: $(ioreg -c IOHIDInterface 2>/dev/null | grep -c IOHIDInterface)"
  ioreg -c IOHIDInterface -l 2>/dev/null \
    | grep -oE '"Product" = "[^"]*"' | sort | uniq -c | sort -rn
  echo

  echo "## hidutil (IOHIDEventSystem view) — keyboard rows"
  hidutil list 2>/dev/null | grep -i -E 'keyboard|trackpad' | sed 's/  */ /g'
  echo "total rows: $(hidutil list 2>/dev/null | grep -c .)"
  echo

  echo "## last grab/stop events"
  grep -E 'hid queue value monitor is (started \(grabbed\)|stopped)' "$LOG" 2>/dev/null | tail -5
  echo

  echo "## log since last 'device_grabber is started'"
  S=$(grep -n 'device_grabber is started' "$LOG" 2>/dev/null | tail -1 | cut -d: -f1)
  [ -n "${S:-}" ] && tail -n "+$S" "$LOG" | head -40
} > "$OUT" 2>&1

echo "snapshot ($LABEL) → $OUT"
