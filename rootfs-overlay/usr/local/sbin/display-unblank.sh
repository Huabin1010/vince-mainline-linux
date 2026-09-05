#!/bin/sh
# Load panel then msm, unblank WLED, HUD. Wi-Fi in the background so
# WCNSS CBC does not delay scanout.
set -eu

klog() { echo "$1" > /dev/kmsg 2>/dev/null || true; }

# simplefb owns fb0 + MDSS clocks for early kmsg. Unbind before msm
# so we do not get two scanouts (INTF1 underrun 04000000) or HUD writing
# splash RAM while MDP scans GEM.
for sfb in /sys/bus/platform/drivers/simple-framebuffer/*.framebuffer; do
	[ -e "$sfb" ] || continue
	echo "$(basename "$sfb")" > /sys/bus/platform/drivers/simple-framebuffer/unbind 2>/dev/null || true
done
klog "vince-diag: simplefb unbound fb0=$(ls /dev/fb* 2>/dev/null | tr '\n' ' ')"

klog "vince-diag: loading panel then msm"
KVER=$(uname -r)
MOD=/lib/modules/$KVER
PANEL_KO="$MOD/kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko"
MSM_KO="$MOD/kernel/drivers/gpu/drm/msm/msm.ko"
if [ -f "$PANEL_KO" ]; then
	insmod "$PANEL_KO" 2>/dev/null || true
fi
if [ -f "$MSM_KO" ]; then
	insmod "$MSM_KO" 2>/dev/null || modprobe msm 2>/dev/null || true
else
	modprobe msm 2>/dev/null || true
fi
klog "vince-diag: kos panel=$(test -f "$PANEL_KO" && echo y || echo n) msm=$(test -f "$MSM_KO" && echo y || echo n) fw=$(ls /lib/firmware/qcom/a530_pm4.fw 2>/dev/null | wc -l)"

for _ in $(seq 1 150); do
	if [ -e /dev/dri/card0 ] && [ -e /dev/fb0 ]; then
		break
	fi
	sleep 0.2
done
sleep 1

if [ -e /sys/class/graphics/fb0/blank ]; then
	echo 0 > /sys/class/graphics/fb0/blank || true
fi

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

klog "vince-diag: fb0=$(cat /sys/class/graphics/fb0/name 2>/dev/null) dri=$(ls /dev/dri 2>/dev/null | tr '\n' ' ')"

RMI=/lib/modules/$KVER/kernel/drivers/input/rmi4
if [ -f "$RMI/rmi_core.ko" ]; then
	insmod "$RMI/rmi_core.ko" 2>/dev/null || true
fi
if [ -f "$RMI/rmi_i2c.ko" ]; then
	insmod "$RMI/rmi_i2c.ko" 2>/dev/null || true
fi

{
	echo "=== $(date -Is 2>/dev/null || date) ==="
	uname -r
	ls -l /dev/dri /dev/fb0 /dev/input 2>/dev/null || true
	ls -l /sys/class/net 2>/dev/null || true
} >> /var/log/vince-display.log 2>&1 || true

klog "vince-diag: starting HUD"
exec /usr/local/sbin/vince-status
