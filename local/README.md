# local — adjustments for this installation

Not upstream: these belong on the camera Pi (`<kamera-pi>`). The website-side fix lives in the
upstream path `html/allsky/runCommands.php`.

| File | Destination on the Pi |
| :--- | :--- |
| `wlan-watch.sh` | `/usr/local/sbin/wlan-watch.sh` (755) |
| `systemd/wlan-watch.service` | `/etc/systemd/system/wlan-watch.service` (644) |
| `systemd/wlan-watch.timer` | `/etc/systemd/system/wlan-watch.timer` (644) |

## Install

```sh
rsync -a local/wlan-watch.sh <kamera-pi>:/tmp/
ssh <kamera-pi> 'sudo install -m 755 /tmp/wlan-watch.sh /usr/local/sbin/wlan-watch.sh'
scp local/systemd/wlan-watch.service local/systemd/wlan-watch.timer <kamera-pi>:/tmp/
ssh <kamera-pi> 'sudo install -m 644 /tmp/wlan-watch.service /tmp/wlan-watch.timer /etc/systemd/system/ && sudo systemctl daemon-reload'
ssh <kamera-pi> 'sudo systemctl enable --now wlan-watch.timer'
```

Dry run, changes nothing: `ssh <kamera-pi> 'sudo /usr/local/sbin/wlan-watch.sh --check-only'`
Check the journal: `ssh <kamera-pi> 'sudo journalctl -t wlan-watch --since -1d'`

The defaults in the script (connection name, gateway, name of the upload target) are examples:
set the real values on install, or pass them as environment variables
(`CON=… GATEWAY=… NAME=… wlan-watch.sh --check-only`). A copy installed before the rename still
answers to `--nur-pruefen`.

## What the watchdog repairs

Runs every 2 minutes, checks address, default route, gateway reply and name resolution, and
repairs in two stages (bring the connection back up, then reload `brcmfmac`), with 15/30 minute
backoffs. Reason: `802-11-wireless.powersave` is on in the Pi image; the radio falls asleep
silently, the driver reports nothing, and from the outside everything runs into a timeout.

## Network settings that belong with it

```sh
# power saving off — takes effect only after down/up, `reapply` cannot set the value
ssh <kamera-pi> 'sudo nmcli con mod <wlan-connection> 802-11-wireless.powersave 2 && sudo nmcli con down <wlan-connection> && sudo nmcli con up <wlan-connection>'

# pin the resolver, otherwise NetworkManager overwrites the Tailscale resolver
ssh <kamera-pi> 'sudo nmcli con mod <wlan-connection> ipv4.dns "100.100.100.100 <router-ip>" ipv4.ignore-auto-dns yes ipv6.dns "fd7a:115c:a1e0::53 <router-ipv6>" ipv6.ignore-auto-dns yes'
```

| Setting in `~/allsky/config/` | Value | Purpose |
| :--- | :--- | :--- |
| `remote_configuration.json` → `intervalSeconds` | 60 | Image refresh of the website. At 5 s the cache buster made the browser reload the 1.6 MB image every 5 s — visible as flicker |
| `settings.json` → `daystokeepremotewebsite` | 10 | Retention of the products on the website; requires `html/allsky/runCommands.php` from this branch |

After changing `remote_configuration.json`, upload it (this is what the WebUI does):

```sh
ssh <kamera-pi> 'cd ~/allsky && ./scripts/upload.sh --remote-web config/remote_configuration.json /srv/allsky configuration.json RemoteWebsite'
```
