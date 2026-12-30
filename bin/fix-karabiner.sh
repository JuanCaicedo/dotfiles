#!/usr/bin/env bash
#
# Recover Karabiner-Elements after sleep/wake breaks remapping, without rebooting.
#
# ===========================================================================
# ROOT CAUSE (established 2026-08-04 by diffing a wedged snapshot against a
# healthy one with bin/karabiner-snapshot.sh):
#
# The daemon sometimes SKIPS LOADING karabiner.json during startup. With no
# profile loaded it grabs nothing — and logs no error at all. A healthy startup
# has two extra lines that a wedged one lacks:
#
#     device_grabber is started.
#     Load /Users/<you>/.config/karabiner/karabiner.json...   <-- healthy only
#     core_configuration is updated.                          <-- healthy only
#     caps lock is found on Apple Internal Keyboard / Trackpad
#     Apple Internal Keyboard / Trackpad ... is started (grabbed).
#
# Everything else is IDENTICAL between the two states: same HID device inventory
# (same IOReg registry IDs for the internal keyboard), same file permissions,
# same launchd jobs, same dext. So this is a RACE IN THE DAEMON'S OWN STARTUP,
# not a system-level HID, driver, or permission fault. `fs_usage` confirmed the
# daemon opens and reads karabiner.json successfully when it wins the race.
#
# THE FIX: restart the daemon until the config load happens, verifying on
# `core_configuration is updated` — NOT on the grab. Verifying on the grab
# cannot distinguish "daemon has no profile" from "loaded fine, grab pending",
# which are different problems needing different levers.
#
# Secondary mechanism (real, but only relevant once the config IS loaded):
# Karabiner won't grab the physical keyboard until the VIRTUAL keyboard is ready,
# and the grab is triggered by Core-Service observing vhid disconnect/reconnect.
# So if the config is loaded and the grab is still pending, bounce vhid while
# Core-Service stays up.
#
# Unverified observation worth knowing: the two fastest one-shot recoveries both
# happened when the daemon was restarted under `fs_usage` tracing, which adds
# overhead to every filesystem call and could plausibly shift the race. n=2, no
# controlled comparison — the retry loop below is the mitigation, not a slowdown.
#
# Dead ends, already ruled out with evidence — don't re-investigate: TCC/Input
# Monitoring, Secure Event Input, config-dir permissions, directory services,
# repair.sh, stale processes (killing the entire stack including the dext does
# not fix it), and the `ignore: true` device rule in karabiner.json.
#
# Every run appends its outcome to ~/.local/state/karabiner-fix.log.
#
set -uo pipefail

LOG=/var/log/karabiner/core_service.log
DEXT='VirtualHIDDevice.dext'
VHID=system/org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon
CORE=system/org.pqrs.service.daemon.Karabiner-Core-Service
APP=/Applications/Karabiner-Elements.app
HISTORY="$HOME/.local/state/karabiner-fix.log"
TIER2_ATTEMPTS=${TIER2_ATTEMPTS:-30}   # override: TIER2_ATTEMPTS=60 fix-karabiner.sh

log_lines() { wc -l < "$LOG" 2>/dev/null || echo 0; }
base=$(log_lines)

# All checks are anchored to a line number so they only ever consider log output
# written AFTER that point. Never test the file's last `(grabbed)` line: a stale
# one sits there for hours while the keyboard is dead.
since() { tail -n "+$(( $1 + 1 ))" "$LOG" 2>/dev/null; }

# Physical keyboards log "(grabbed)"; the virtual one logs "(observed)". Matching
# only "(grabbed)" avoids false positives, and not hardcoding a device name keeps
# this working with external keyboards and docks.
grabbed_since()       { since "$1" | grep -q 'hid queue value monitor is started (grabbed)'; }
config_loaded_since() { since "$1" | grep -q 'core_configuration is updated'; }

# Wait up to $1 seconds for a grab (measured from script start).
wait_for_grab() {
  for _ in $(seq 1 "$1"); do
    sleep 1
    grabbed_since "$base" && return 0
  done
  return 1
}

# Does the CURRENTLY running daemon have a config? Looks only at the most recent
# startup block, which is what decides whether we need tier 1 or tier 2.
current_daemon_has_config() {
  local s
  s=$(grep -n 'device_grabber is started' "$LOG" 2>/dev/null | tail -1 | cut -d: -f1)
  [ -n "$s" ] || return 1
  tail -n "+$s" "$LOG" | grep -q 'core_configuration is updated'
}

note()   { mkdir -p "$(dirname "$HISTORY")" 2>/dev/null || true
           printf '%s\t%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$HISTORY" 2>/dev/null || true; }
finish() { echo "$1"; note "$1"; }

bounce_vhid()  { sudo launchctl kickstart -k "$VHID"; }
restart_core() { sudo launchctl kickstart -k "$CORE"; }

# Reload the DriverKit extension. Safe: DriverKit drivers are crash-isolated
# userspace processes that macOS relaunches automatically. Never hardcode the
# pid — it changes on every reload.
reload_dext() {
  local pid new
  pid=$(pgrep -f "$DEXT" | head -1) || true
  [ -n "$pid" ] || { echo "  dext not running"; return 1; }
  echo "  killing dext (pid $pid); macOS will reload it"
  sudo kill -9 "$pid" || return 1
  for _ in $(seq 1 12); do
    sleep 1
    new=$(pgrep -f "$DEXT" | head -1) || true
    if [ -n "${new:-}" ] && [ "$new" != "$pid" ]; then
      echo "  dext reloaded (pid $new)"
      return 0
    fi
  done
  echo "  dext did not come back"
  return 1
}

# Only relaunch the app if we were the ones who killed it — otherwise a
# successful run pops the Settings window open for no reason.
ui_killed=0
kill_ui() {
  if pkill -9 -f "Karabiner-Elements.app/Contents/MacOS/Karabiner-Elements" 2>/dev/null; then
    ui_killed=1
  fi
  return 0
}
restore_ui() { [ "$ui_killed" = 1 ] && open -a "$APP" 2>/dev/null || true; }
trap restore_ui EXIT

if [ ! -r "$LOG" ]; then
  echo "❌ Cannot read $LOG — is Karabiner installed? (needs sudo to read)"
  exit 1
fi

echo "Recovering Karabiner (needs sudo for the root daemons)…"

# --- Diagnose first, so we start at the tier that matches the actual fault ---
if current_daemon_has_config; then
  echo "▸ Diagnosis: config IS loaded — the grab is merely pending"
  echo "▸ Tier 1: bounce the virtual HID daemon (Core-Service stays up)"
  bounce_vhid
  if wait_for_grab 8; then
    finish "✅ grabbed — tier 1 (vhid bounce)"
    exit 0
  fi
  echo "  still not grabbed"
else
  echo "▸ Diagnosis: daemon has NO config loaded — it lost the startup race"
  echo "  (skipping tier 1; bouncing vhid cannot help a daemon with no profile)"
fi

# --- Tier 2: restart the daemon until the config load lands. ----------------
# Attempt count is set by measured odds, not intuition. Per-restart probability
# of the config load varies a lot by day — measured 46% on 2026-08-05 (42/92
# startups) and 8.5% on 2026-08-06 (8/94) after a bad wake. At 8.5%: 8 attempts
# = 50% chance of recovery, 25 = 89%, 35 = 96%. An earlier 6-attempt version
# looked "reliable" purely because it ran on good days, then failed 8 times
# straight on a bad one. No smarter recipe has survived the data — the outcome
# looks probabilistic, so buy enough tries instead. ~5s each, so 30 ≈ 2.5 min.
echo "▸ Tier 2: restart Core-Service until the config loads (up to $TIER2_ATTEMPTS tries)"
kill_ui
for attempt in $(seq 1 "$TIER2_ATTEMPTS"); do
  mark=$(log_lines)          # per-attempt anchor: a load from an EARLIER attempt
  restart_core               # must not make this attempt look successful
  sleep 4
  if config_loaded_since "$mark"; then
    echo "  attempt $attempt: config loaded ✓"
    if wait_for_grab 8; then
      finish "✅ grabbed — tier 2 (config loaded on attempt $attempt)"
      exit 0
    fi
    bounce_vhid              # config is loaded, so the vhid transition is the trigger
    if wait_for_grab 10; then
      finish "✅ grabbed — tier 2 (config attempt $attempt + vhid bounce)"
      exit 0
    fi
  else
    echo "  attempt $attempt: daemon skipped the config load (lost the race)"
  fi
done

# --- Tier 3: reload the DriverKit extension, then retry the tier-2 order. ---
echo "▸ Tier 3: reload the DriverKit extension"
for attempt in 1 2; do
  if reload_dext; then
    mark=$(log_lines)
    restart_core
    sleep 4
    config_loaded_since "$mark" \
      && echo "  attempt $attempt: config loaded ✓" \
      || echo "  attempt $attempt: still no config load"
    bounce_vhid
    if wait_for_grab 12; then
      finish "✅ grabbed — tier 3 (dext reload, attempt $attempt)"
      exit 0
    fi
  fi
  echo "  attempt $attempt: not grabbed"
done

if config_loaded_since "$base"; then
  finish "❌ config loaded at some point but never grabbed"
  echo "   The daemon HAS a profile, so this is NOT the usual startup race —"
  echo "   the grab itself is failing. Capture state and compare:"
else
  finish "❌ daemon never loaded the config across all attempts"
  echo "   Every restart lost the startup race; re-running often wins it."
fi
echo
echo "   tail -40 $LOG"
echo "   The gate after 'device_grabber is started' is:"
echo "     Load /Users/\$USER/.config/karabiner/karabiner.json..."
echo "     core_configuration is updated."
echo "   Absent → no profile, grabs nothing, logs no error. That is the bug."
echo "   History:   $HISTORY"
echo "   Snapshot:  bin/karabiner-snapshot.sh"
exit 1
