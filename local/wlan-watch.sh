#!/usr/bin/env bash
# wlan-watch — hält die WLAN-Verbindung der Allsky-Pi am Leben.
#
# Einmal pro Lauf geprüft (systemd-Timer, alle 2 Minuten):
#   Adresse da? Standardweg da? Antwortet das Gateway? Löst der Name auf?
#
# Wird es zwei Läufe in Folge schlecht, greift das Skript ein — in zwei Stufen:
#   1. Verbindung neu aufbauen (nmcli con down/up), höchstens alle 15 Minuten
#   2. Funk-Modul neu laden (modprobe -r/-i brcmfmac), höchstens alle 30 Minuten
# Stufe 2 weckt einen hängenden Funkteil ohne Reboot.
#
# Warum: Am 10.12.2026 hat der Zugangspunkt die Pi rausgeworfen (Bandsteuerung),
# die Pi bekam keine Pacht mehr und hat danach 15,5 Stunden lang NICHTS mehr
# versucht — kein Scan, kein Neuversuch. Von außen war sie unerreichbar, die
# Kamera lief weiter. Dieser Wächter ist der fehlende Neuversuch.
#
# Aufruf:  wlan-watch.sh              normaler Lauf (greift ein)
#          wlan-watch.sh --nur-pruefen  nur prüfen und berichten, nichts tun
#
# Rückgabe: 0 in Ordnung oder erfolgreich geheilt · 1 erfolglos · 2 Sperre aktiv
set -u

# Werte sind für Tests überschreibbar: GATEWAY=192.168.179.99 wlan-watch.sh --nur-pruefen
CON=${CON:-wlan-allsky}
DEV=${DEV:-wlan0}
GATEWAY=${GATEWAY:-192.168.179.1}
NAME=${NAME:-sterne.manee-pancake.ts.net}   # der Name, den der Upload auflösen muss

MAX_FEHL=2            # so viele Läufe in Folge müssen scheitern
SPERRE_STUFE1=900     # 15 min zwischen zwei Verbindungs-Neuaufbauten
SPERRE_STUFE2=1800    # 30 min zwischen zwei Modul-Neuladungen

# modprobe liegt in /sbin — das ist nicht in jedem PATH (im systemd-Lauf schon).
MODPROBE=$(command -v modprobe 2>/dev/null || echo /sbin/modprobe)
[ -x "$MODPROBE" ] || MODPROBE=/usr/sbin/modprobe

ZAEHLER=/run/wlan-watch.fehler
SPERRE1=/run/wlan-watch.stufe1
SPERRE2=/run/wlan-watch.stufe2

NUR_PRUEFEN=0
[ "${1:-}" = "--nur-pruefen" ] && NUR_PRUEFEN=1

log() { logger -t wlan-watch -- "$*"; printf 'wlan-watch: %s\n' "$*"; }

pruefe() {
    ip -4 addr show "$DEV" 2>/dev/null | grep -q "inet " || { echo "  keine IPv4-Adresse"; return 1; }
    ip route 2>/dev/null | grep -q "default .*$DEV" || { echo "  kein Standardweg"; return 1; }
    ping -c 2 -W 2 "$GATEWAY" >/dev/null 2>&1 || { echo "  Gateway antwortet nicht"; return 1; }
    getent hosts "$NAME" >/dev/null 2>&1 || { echo "  Name $NAME löst nicht auf"; return 1; }
    return 0
}

# Sperre: war der letzte Eingriff zu kurz her?
gesperrt() {   # $1 = Sperrdatei, $2 = Sekunden
    [ -f "$1" ] || return 1
    local letzter jetzt
    letzter=$(cat "$1" 2>/dev/null || echo 0)
    jetzt=$(date +%s)
    [ $((jetzt - letzter)) -lt "$2" ]
}

stempel() { date +%s > "$1"; }

if pruefe; then
    [ -f "$ZAEHLER" ] && { rm -f "$ZAEHLER"; log "Verbindung wieder in Ordnung"; }
    [ "$NUR_PRUEFEN" = 1 ] && echo "  Prüfung: in Ordnung"
    exit 0
fi

[ "$NUR_PRUEFEN" = 1 ] && { log "Prüfung fehlgeschlagen (nur Bericht, kein Eingriff)"; exit 1; }

n=0
[ -f "$ZAEHLER" ] && n=$(cat "$ZAEHLER" 2>/dev/null || echo 0)
n=$((n + 1)); echo "$n" > "$ZAEHLER"
log "Prüfung fehlgeschlagen ($n/$MAX_FEHL)"
[ "$n" -lt "$MAX_FEHL" ] && exit 0

# --- Stufe 1: Verbindung neu aufbauen ---------------------------------------
if gesperrt "$SPERRE1" "$SPERRE_STUFE1"; then
    log "Stufe 1 übersprungen (Sperre) — Stufe 2 prüfen"
else
    log "Stufe 1: $CON neu aufbauen"
    stempel "$SPERRE1"
    nmcli con down "$CON" >/dev/null 2>&1
    sleep 3
    nmcli con up "$CON" >/dev/null 2>&1
    sleep 12
    if pruefe; then log "Stufe 1 erfolgreich"; rm -f "$ZAEHLER"; exit 0; fi
fi

# --- Stufe 2: Funk-Modul neu laden -----------------------------------------
if gesperrt "$SPERRE2" "$SPERRE_STUFE2"; then
    log "Stufe 2 übersprungen (Sperre) — Handarbeit nötig"
    exit 2
fi
log "Stufe 2: brcmfmac neu laden"
stempel "$SPERRE2"
"$MODPROBE" -r brcmfmac && "$MODPROBE" brcmfmac
sleep 20
nmcli con up "$CON" >/dev/null 2>&1
sleep 15
if pruefe; then log "Stufe 2 erfolgreich"; rm -f "$ZAEHLER"; exit 0; fi

log "FEHLER: WLAN bleibt tot — von Hand nachsehen"
exit 1
