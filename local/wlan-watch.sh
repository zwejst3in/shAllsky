#!/usr/bin/env bash
# wlan-watch — keeps the Allsky Pi's Wi-Fi connection alive.
#
# Checked once per run (systemd timer, every 2 minutes):
#   address present? default route present? does the gateway answer? does the name resolve?
#
# If it fails two runs in a row the script steps in, in two stages:
#   1. bring the connection back up (nmcli con down/up), at most every 15 minutes
#   2. reload the radio module (modprobe -r/-i brcmfmac), at most every 30 minutes
# Stage 2 wakes a wedged radio without a reboot.
#
# Why: on 2026-12-10 the access point dropped the Pi (band steering); the Pi
# stopped getting a lease and then tried NOTHING for 15.5 hours — no scan, no
# retry. From the outside it was unreachable while the camera kept running.
# This watchdog is that missing retry.
#
# Usage:  wlan-watch.sh                normal run (intervenes)
#         wlan-watch.sh --check-only   check and report only, change nothing
#
# Exit: 0 fine or repaired · 1 failed · 2 backoff active
set -u

# Values can be overridden for tests: GATEWAY=192.168.1.99 wlan-watch.sh --check-only
CON=${CON:-wlan}
DEV=${DEV:-wlan0}
GATEWAY=${GATEWAY:-192.168.1.1}
NAME=${NAME:-upload-target.example.ts.net}   # the name the upload has to resolve

MAX_FAILS=2           # this many consecutive runs have to fail
BACKOFF_STAGE1=900    # 15 min between two connection rebuilds
BACKOFF_STAGE2=1800   # 30 min between two module reloads

# modprobe lives in /sbin — not in every PATH (it is in the systemd run).
MODPROBE=$(command -v modprobe 2>/dev/null || echo /sbin/modprobe)
[ -x "$MODPROBE" ] || MODPROBE=/usr/sbin/modprobe

COUNTER=/run/wlan-watch.fails
LOCK1=/run/wlan-watch.stage1
LOCK2=/run/wlan-watch.stage2

CHECK_ONLY=0
[ "${1:-}" = "--check-only" ] && CHECK_ONLY=1

log() { logger -t wlan-watch -- "$*"; printf 'wlan-watch: %s\n' "$*"; }

check() {
    ip -4 addr show "$DEV" 2>/dev/null | grep -q "inet " || { echo "  no IPv4 address"; return 1; }
    ip route 2>/dev/null | grep -q "default .*$DEV" || { echo "  no default route"; return 1; }
    ping -c 2 -W 2 "$GATEWAY" >/dev/null 2>&1 || { echo "  gateway does not answer"; return 1; }
    getent hosts "$NAME" >/dev/null 2>&1 || { echo "  name $NAME does not resolve"; return 1; }
    return 0
}

# Backoff: was the last intervention too recent?
backed_off() {   # $1 = lock file, $2 = seconds
    [ -f "$1" ] || return 1
    local last now
    last=$(cat "$1" 2>/dev/null || echo 0)
    now=$(date +%s)
    [ $((now - last)) -lt "$2" ]
}

stamp() { date +%s > "$1"; }

if check; then
    [ -f "$COUNTER" ] && { rm -f "$COUNTER"; log "connection is fine again"; }
    [ "$CHECK_ONLY" = 1 ] && echo "  check: fine"
    exit 0
fi

[ "$CHECK_ONLY" = 1 ] && { log "check failed (report only, no intervention)"; exit 1; }

n=0
[ -f "$COUNTER" ] && n=$(cat "$COUNTER" 2>/dev/null || echo 0)
n=$((n + 1)); echo "$n" > "$COUNTER"
log "check failed ($n/$MAX_FAILS)"
[ "$n" -lt "$MAX_FAILS" ] && exit 0

# --- Stage 1: rebuild the connection ----------------------------------------
if backed_off "$LOCK1" "$BACKOFF_STAGE1"; then
    log "stage 1 skipped (backoff) — checking stage 2"
else
    log "stage 1: bringing $CON back up"
    stamp "$LOCK1"
    nmcli con down "$CON" >/dev/null 2>&1
    sleep 3
    nmcli con up "$CON" >/dev/null 2>&1
    sleep 12
    if check; then log "stage 1 succeeded"; rm -f "$COUNTER"; exit 0; fi
fi

# --- Stage 2: reload the radio module ---------------------------------------
if backed_off "$LOCK2" "$BACKOFF_STAGE2"; then
    log "stage 2 skipped (backoff) — manual work required"
    exit 2
fi
log "stage 2: reloading brcmfmac"
stamp "$LOCK2"
"$MODPROBE" -r brcmfmac && "$MODPROBE" brcmfmac
sleep 20
nmcli con up "$CON" >/dev/null 2>&1
sleep 15
if check; then log "stage 2 succeeded"; rm -f "$COUNTER"; exit 0; fi

log "ERROR: Wi-Fi stays dead — look at it by hand"
exit 1
