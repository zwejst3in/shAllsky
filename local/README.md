# local — Anpassungen dieser Installation

Nicht Upstream: gehört auf die Kamera-Pi (`shallsky`). Die website-seitige Korrektur liegt
dagegen im Upstream-Pfad `html/allsky/runCommands.php`.

| Datei | Ziel auf der Pi |
| :--- | :--- |
| `wlan-watch.sh` | `/usr/local/sbin/wlan-watch.sh` (755) |
| `systemd/wlan-watch.service` | `/etc/systemd/system/wlan-watch.service` (644) |
| `systemd/wlan-watch.timer` | `/etc/systemd/system/wlan-watch.timer` (644) |

## Einspielen

```sh
rsync -a local/wlan-watch.sh shallsky:/tmp/
ssh shallsky 'sudo install -m 755 /tmp/wlan-watch.sh /usr/local/sbin/wlan-watch.sh'
scp local/systemd/wlan-watch.service local/systemd/wlan-watch.timer shallsky:/tmp/
ssh shallsky 'sudo install -m 644 /tmp/wlan-watch.service /tmp/wlan-watch.timer /etc/systemd/system/ && sudo systemctl daemon-reload'
ssh shallsky 'sudo systemctl enable --now wlan-watch.timer'
```

Trockenlauf ohne Eingriff: `ssh shallsky 'sudo /usr/local/sbin/wlan-watch.sh --nur-pruefen'`
Kontrolle: `ssh shallsky 'sudo journalctl -t wlan-watch --since -1d'`

## Was der Wächter heilt

Läuft alle 2 Minuten, prüft Adresse, Standardweg, Gateway-Antwort und Namensauflösung und
heilt zweistufig (Verbindung neu aufbauen, dann `brcmfmac` neu laden), mit Sperren 15/30 min.
Grund: `802-11-wireless.powersave` ist im Pi-Image an; der Funk schläft still ein, der
Treiber meldet nichts, von außen läuft alles in den Timeout.

## Netz-Einstellungen, die dazugehören

```sh
# Energiesparen aus — wirkt erst nach down/up, `reapply` kann den Wert nicht setzen
ssh shallsky 'sudo nmcli con mod wlan-allsky 802-11-wireless.powersave 2 && sudo nmcli con down wlan-allsky && sudo nmcli con up wlan-allsky'

# Resolver festnageln, sonst überschreibt NetworkManager den Tailscale-Resolver
ssh shallsky 'sudo nmcli con mod wlan-allsky ipv4.dns "100.100.100.100 192.168.179.1" ipv4.ignore-auto-dns yes ipv6.dns "fd7a:115c:a1e0::53 fde3:ec3c:433d:1:e72:74ff:feca:8083" ipv6.ignore-auto-dns yes'
```

| Einstellung in `~/allsky/config/` | Wert | Zweck |
| :--- | :--- | :--- |
| `remote_configuration.json` → `intervalSeconds` | 60 | Bild-Takt der Website. Bei 5 s lud der Browser wegen des Cache-Busters alle 5 s das 1,6-MB-Bild neu — sichtbar als Flackern |
| `settings.json` → `daystokeepremotewebsite` | 10 | Aufbewahrung der Produkte auf der Website; setzt `html/allsky/runCommands.php` aus diesem Branch voraus |

Nach Änderungen an `remote_configuration.json` hochladen (genau das tut die WebUI):

```sh
ssh shallsky 'cd ~/allsky && ./scripts/upload.sh --remote-web config/remote_configuration.json /srv/allsky configuration.json RemoteWebsite'
```
