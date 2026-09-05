#!/bin/sh
# Unblank msm DRM, restore backlight, then own the panel with the HUD.
set -eu

modprobe msm 2>/dev/null || true
PANEL_KO="/lib/modules/$(uname -r)/kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko"
if [ -f "$PANEL_KO" ]; then
	insmod "$PANEL_KO" 2>/dev/null || true
fi

for _ in $(seq 1 150); do
	if [ -e /dev/dri/card0 ] && [ -e /dev/fb0 ]; then
		break
	fi
	sleep 0.2
done
sleep 1

# TD4310 TDDI touch (Lansi @ 0x70) only answers after DSI is up.
KVER=$(uname -r)
RMI=/lib/modules/$KVER/kernel/drivers/input/rmi4
if [ -f "$RMI/rmi_core.ko" ]; then
	insmod "$RMI/rmi_core.ko" 2>/dev/null || true
fi
if [ -f "$RMI/rmi_i2c.ko" ]; then
	insmod "$RMI/rmi_i2c.ko" 2>/dev/null || true
fi
sleep 1

# Pronto WCN3660B: blobs live in /lib/firmware/qcom/; PIL asks for wcnss.mdt.
for f in /lib/firmware/qcom/wcnss.*; do
	[ -e "$f" ] || continue
	base=$(basename "$f")
	[ -e "/lib/firmware/$base" ] || ln -sfn "qcom/$base" "/lib/firmware/$base"
done
if [ -x /usr/local/sbin/vince-wlan-prep.sh ]; then
	/usr/local/sbin/vince-wlan-prep.sh || true
fi
modprobe qcom_wcnss_pil 2>/dev/null || true
modprobe wcnss_ctrl 2>/dev/null || true
# NV + CBC before wifi child is populated.
sleep 3
modprobe wcn36xx 2>/dev/null || true
for _ in $(seq 1 50); do
	[ -e /sys/class/net/wlan0 ] && break
	sleep 0.2
done
ip link set wlan0 up 2>/dev/null || true
systemctl start wpa_supplicant 2>/dev/null || true

if [ -e /sys/class/graphics/fb0/blank ]; then
	echo 0 > /sys/class/graphics/fb0/blank || true
fi

# DRM panel probe resets WLED to 0. Always unblank after card0 exists.
for d in /sys/class/backlight/*; do
	[ -d "$d" ] || continue
	case "$(basename "$d")" in
		*button*|*kbd*|*keyboard*) continue ;;
	esac
	echo 0 > "$d/bl_power" 2>/dev/null || true
	max=$(cat "$d/max_brightness" 2>/dev/null || echo 0)
	[ "$max" -gt 0 ] 2>/dev/null || continue
	pct=""
	if [ -f /var/lib/vince/hud.conf ]; then
		pct=$(awk -F= '/^bl=/{print $2; exit}' /var/lib/vince/hud.conf 2>/dev/null || true)
	fi
	if [ -n "$pct" ] && [ "$pct" -ge 1 ] && [ "$pct" -le 100 ]; then
		val=$((1 + pct * (max - 1) / 100))
		echo "$val" > "$d/brightness" 2>/dev/null || true
	else
		echo "$max" > "$d/brightness" 2>/dev/null || true
	fi
done

for d in /sys/class/rfkill/*; do
	[ -d "$d" ] || continue
	echo 1 > "$d/state" 2>/dev/null || true
done
rfkill unblock all >/dev/null 2>&1 || true

{
	echo "=== $(date -Is 2>/dev/null || date) ==="
	uname -r
	ls -l /dev/dri /dev/fb0 /dev/input 2>/dev/null || true
	ls -l /sys/class/net 2>/dev/null || true
	cat /proc/bus/input/devices 2>/dev/null || true
} >> /var/log/vince-display.log 2>&1 || true

exec /usr/local/sbin/vince-status
