#!/bin/sh
# WCN3660B: once the AP rate control drops our RX to HT MCS 0 it stays
# there (~40 KB/s) until we reassociate; CPU/governor fixes do not bring
# it back. Idle background traffic (16-35 KB/15 s) is indistinguishable
# from a stuck download by byte count, so act on MCS 0 alone once it has
# persisted for NEED samples. Cooldown doubles after each reassociation
# that does not stick, so a link that is genuinely MCS 0 cannot loop.
set -u

IF=wlan0
INTERVAL=15
NEED=4
COOLDOWN_MIN=300
COOLDOWN_MAX=3600

klog() { echo "vince-wifi-watchdog: $1" > /dev/kmsg 2>/dev/null || true; }

hits=0
cooldown=$COOLDOWN_MIN
last_fix=$((-COOLDOWN_MAX))

while :; do
	sleep "$INTERVAL"
	if [ -d "/sys/class/net/$IF" ] &&
	   iw dev "$IF" link 2>/dev/null |
	   grep -Eq 'rx bitrate:.* MCS 0( |$)'; then
		hits=$((hits + 1))
	else
		hits=0
		now=$(cut -d. -f1 /proc/uptime)
		[ $((now - last_fix)) -ge "$COOLDOWN_MAX" ] &&
			cooldown=$COOLDOWN_MIN
		continue
	fi
	[ "$hits" -ge "$NEED" ] || continue

	now=$(cut -d. -f1 /proc/uptime)
	[ $((now - last_fix)) -ge "$cooldown" ] || continue
	con=$(nmcli -t -g GENERAL.CONNECTION device show "$IF" 2>/dev/null)
	[ -n "$con" ] || continue

	# Back off only if the previous fix did not hold for a full cooldown.
	if [ $((now - last_fix)) -lt $((cooldown * 2)) ]; then
		cooldown=$((cooldown * 2))
		[ "$cooldown" -le "$COOLDOWN_MAX" ] || cooldown=$COOLDOWN_MAX
	else
		cooldown=$COOLDOWN_MIN
	fi
	klog "rx stuck at MCS 0 for $((hits * INTERVAL))s, reassociating '$con' (next cooldown ${cooldown}s)"
	nmcli connection up "$con" >/dev/null 2>&1 ||
		klog "reassociate failed"
	last_fix=$now
	hits=0
done
