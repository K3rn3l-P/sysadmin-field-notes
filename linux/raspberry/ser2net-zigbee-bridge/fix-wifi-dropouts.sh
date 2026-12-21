#!/bin/bash
# fix-wifi-dropouts.sh – brings the bridge back when its Wi-Fi drops and never reconnects
# usage: sudo ./fix-wifi-dropouts.sh [extra-ip ...]
#
# Applies three things, all idempotent and all working offline:
#   1. the journal survives reboots, so the next dropout leaves evidence
#   2. Wi-Fi power saving off on the active connection
#   3. a timer that pings the gateway (plus any extra IPs given) every minute and escalates:
#      radio off/on after 3 min, driver reload after 6, reboot after 10 (at most once an hour)
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
  echo "❌ Run as root (sudo)."
  exit 1
fi

IFACE=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2 == "wifi" {print $1; exit}')
if [[ -z "$IFACE" ]]; then
  echo "❌ No Wi-Fi device managed by NetworkManager."
  exit 1
fi

CONNECTION=$(nmcli -g GENERAL.CONNECTION device show "$IFACE")
if [[ -z "$CONNECTION" ]]; then
  echo "❌ $IFACE is not connected; run this while the Wi-Fi is up."
  exit 1
fi

GATEWAY=$(ip -4 route show default dev "$IFACE" | awk '{print $3; exit}')
if [[ -z "$GATEWAY" ]]; then
  echo "❌ No default gateway on $IFACE."
  exit 1
fi

# Read now: once the chip hangs the interface can vanish, and the module name with it.
MODULE=$(basename "$(readlink -f "/sys/class/net/$IFACE/device/driver/module")")

echo "📝 Interface: $IFACE ($MODULE), connection: $CONNECTION"
echo "📝 Targets: $GATEWAY $*"

echo "📝 1/3 — persistent journal ..."
# Raspberry Pi OS ships /usr/lib/systemd/journald.conf.d/40-rpi-volatile-storage.conf, and any
# drop-in beats journald.conf itself: Storage=persistent there is silently ignored.
install -d -m 755 /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/60-persistent.conf <<'CONF'
[Journal]
Storage=persistent
SystemMaxUse=50M
CONF
systemctl restart systemd-journald
journalctl --flush

echo "📝 2/3 — Wi-Fi power saving off ..."
nmcli connection modify "$CONNECTION" 802-11-wireless.powersave 2

echo "📝 3/3 — Wi-Fi watchdog every minute ..."
cat > /etc/default/wifi-watchdog <<CONF
IFACE="$IFACE"
MODULE="$MODULE"
TARGETS="$GATEWAY $*"
CONF

cat > /usr/local/sbin/wifi-watchdog.sh <<'CHECK'
#!/bin/bash
# The Wi-Fi can drop and stay down while the board keeps running: NetworkManager retries forever
# without success, and the hardware watchdog only catches kernel hangs.
set -u
# shellcheck disable=SC1091
. /etc/default/wifi-watchdog
# Overridable so the escalation can be tested against an address that never answers.
TARGETS="${WIFI_WATCHDOG_TARGETS:-$TARGETS}"
STATE=/run/wifi-watchdog.fails

cycle_radio() {
  nmcli radio wifi off; sleep 5; nmcli radio wifi on
}

for t in $TARGETS; do
  if ping -c1 -W3 -I "$IFACE" "$t" >/dev/null 2>&1; then
    if [ -e "$STATE" ]; then
      logger -t wifi-watchdog "network back after $(cat "$STATE") min"
      rm -f "$STATE"
    fi
    exit 0
  fi
done

fails=$(( $(cat "$STATE" 2>/dev/null || echo 0) + 1 ))
echo "$fails" > "$STATE"
logger -t wifi-watchdog "no reply from $TARGETS for $fails min; $(nmcli -t -f DEVICE,STATE device | tr '\n' ' ')"

if [ "$fails" -eq 3 ]; then
  logger -t wifi-watchdog "cycling the Wi-Fi radio"
  cycle_radio
elif [ "$fails" -eq 6 ]; then
  logger -t wifi-watchdog "reloading $MODULE"
  # shellcheck disable=SC2046
  modprobe -r $(ls "/sys/module/$MODULE/holders" 2>/dev/null) "$MODULE"
  sleep 5
  modprobe "$MODULE"
elif [ "$fails" -ge 10 ] && [ $(( fails % 10 )) -eq 0 ]; then
  # More than one reboot an hour would only loop while the access point itself is down.
  if [ "$(cut -d. -f1 /proc/uptime)" -ge 3600 ]; then
    logger -t wifi-watchdog "rebooting"
    systemctl reboot
  else
    logger -t wifi-watchdog "up for less than an hour, cycling the radio instead of rebooting"
    cycle_radio
  fi
fi
CHECK
chmod 755 /usr/local/sbin/wifi-watchdog.sh

cat > /etc/systemd/system/wifi-watchdog.service <<'UNIT'
[Unit]
Description=Recover the Wi-Fi link when the LAN stops answering

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/wifi-watchdog.sh
UNIT

cat > /etc/systemd/system/wifi-watchdog.timer <<'UNIT'
[Unit]
Description=Check the Wi-Fi link every minute

[Timer]
OnBootSec=3min
OnUnitActiveSec=1min
AccuracySec=5s

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now wifi-watchdog.timer

# Bringing the connection up again applies the power setting; it drops the link for a few seconds,
# so it runs detached and an SSH session survives it.
systemd-run --quiet --on-active=5 nmcli connection up "$CONNECTION"

echo
echo "✅ Done. The Wi-Fi reconnects in 5 seconds to apply the power setting."
systemd-analyze cat-config systemd/journald.conf | grep -E '^Storage=' | tail -1 | sed 's/^/   journal /'
systemctl list-timers wifi-watchdog.timer --no-pager | sed -n '2p'
