#!/bin/sh
# Original working path (pre-Docker): load msm DRM, unblank WLED, then HUD.
# LK simplefb is only a fallback; video-mode DSI must be driven by MDP
# or the aftermarket panel slowly fades to black with backlight on.
mkdir -p /var/log

echo "vince-diag: loading msm" > /dev/kmsg
KVER=$(uname -r)
MOD=/lib/modules/$KVER
for rel in \
	kernel/drivers/soc/qcom/ubwc_config.ko \
	kernel/drivers/soc/qcom/mdt_loader.ko \
	kernel/drivers/soc/qcom/llcc-qcom.ko \
	kernel/drivers/soc/qcom/ocmem.ko \
	kernel/drivers/gpu/drm/drm_exec.ko \
	kernel/drivers/gpu/drm/drm_gpuvm.ko \
	kernel/drivers/gpu/drm/scheduler/gpu-sched.ko \
	kernel/drivers/media/cec/core/cec.ko \
	kernel/drivers/gpu/drm/drm_kms_helper.ko \
	kernel/drivers/gpu/drm/display/drm_display_helper.ko \
	kernel/drivers/gpu/drm/clients/drm_client_lib.ko \
	kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko \
	kernel/drivers/gpu/drm/msm/msm.ko
do
	[ -f "$MOD/$rel" ] && insmod "$MOD/$rel" 2>/dev/null || true
done

for _ in $(seq 1 150); do
	if [ -e /dev/dri/card0 ] && [ -e /dev/fb0 ]; then
		break
	fi
	sleep 0.2
done
sleep 1

unblank_backlight() {
	if [ -e /sys/class/graphics/fb0/blank ]; then
		echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null || true
	fi
	for d in /sys/class/backlight/*; do
		[ -d "$d" ] || continue
		case "$(basename "$d")" in
			*button*|*kbd*|*keyboard*) continue ;;
		esac
		echo 0 > "$d/bl_power" 2>/dev/null || true
		max=$(cat "$d/max_brightness" 2>/dev/null || echo 0)
		[ "$max" -gt 0 ] 2>/dev/null || continue
		echo "$max" > "$d/brightness" 2>/dev/null || true
	done
}

# DRM panel probe resets WLED to 0. Unblank after card0 exists.
unblank_backlight

{
	echo "vince-diag: uname=$(uname -r)"
	echo "vince-diag: fb name=$(cat /sys/class/graphics/fb0/name 2>/dev/null)"
	echo "vince-diag: fb size=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null) bpp=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null) stride=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)"
	echo "vince-diag: dri=$(ls /dev/dri 2>/dev/null)"
	echo "vince-diag: lsmod=$(lsmod | awk 'NR<=12{printf "%s ",$1}')"
} > /var/log/vince-diag.txt 2>&1
while read -r line; do echo "$line" > /dev/kmsg; done < /var/log/vince-diag.txt 2>/dev/null || true

RMI=/lib/modules/$KVER/kernel/drivers/input/rmi4
[ -f "$RMI/rmi_core.ko" ] && insmod "$RMI/rmi_core.ko" 2>/dev/null || true
[ -f "$RMI/rmi_i2c.ko" ] && insmod "$RMI/rmi_i2c.ko" 2>/dev/null || true

(
	for f in /lib/firmware/qcom/wcnss.*; do
		[ -e "$f" ] || continue
		base=$(basename "$f")
		[ -e "/lib/firmware/$base" ] || ln -sfn "qcom/$base" "/lib/firmware/$base"
	done
	[ -x /usr/local/sbin/vince-wlan-prep.sh ] && /usr/local/sbin/vince-wlan-prep.sh || true
	modprobe qcom_wcnss_pil 2>/dev/null || true
	modprobe wcnss_ctrl 2>/dev/null || true
	sleep 3
	modprobe wcn36xx 2>/dev/null || true
	ip link set wlan0 up 2>/dev/null || true
	systemctl start wpa_supplicant 2>/dev/null || true
	rfkill unblock all >/dev/null 2>&1 || true
) >>/var/log/vince-wlan.log 2>&1 &

unblank_backlight
echo "vince-diag: starting HUD" > /dev/kmsg
exec /usr/local/sbin/vince-status
