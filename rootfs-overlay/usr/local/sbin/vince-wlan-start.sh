#!/bin/sh
# Bring up Pronto WCN3660B after udevd is READY and persist MAC is staged.
# Do not start wpa_supplicant here — NetworkManager owns it. Starting both
# made nmcli/HUD connects fail (two supplicants on one iface).
set -eu

klog() { echo "$1" > /dev/kmsg 2>/dev/null || true; }

KVER=$(uname -r)
MOD=/lib/modules/$KVER
load() {
	ko=$1
	if [ -f "$ko" ]; then
		insmod "$ko" 2>/dev/null || true
	fi
}

for f in /lib/firmware/qcom/wcnss.*; do
	[ -e "$f" ] || continue
	base=$(basename "$f")
	[ -e "/lib/firmware/$base" ] || ln -sfn "qcom/$base" "/lib/firmware/$base"
done

if [ -x /usr/local/sbin/vince-wlan-prep.sh ]; then
	/usr/local/sbin/vince-wlan-prep.sh || true
fi

load "$MOD/kernel/drivers/soc/qcom/mdt_loader.ko"
load "$MOD/kernel/drivers/remoteproc/qcom_pil_info.ko"
load "$MOD/kernel/drivers/remoteproc/qcom_common.ko"
load "$MOD/kernel/drivers/remoteproc/qcom_q6v5.ko"
load "$MOD/kernel/drivers/remoteproc/qcom_wcnss_pil.ko"
modprobe qcom_wcnss_pil 2>/dev/null || true
load "$MOD/kernel/drivers/soc/qcom/wcnss_ctrl.ko"
modprobe wcnss_ctrl 2>/dev/null || true

# NV download + CBC (wcnss_ctrl waits up to 10s in kernel).
sleep 3

load "$MOD/kernel/drivers/net/wireless/ath/wcn36xx/wcn36xx.ko"
modprobe wcn36xx 2>/dev/null || true

for _ in $(seq 1 40); do
	[ -e /sys/class/net/wlan0 ] && break
	sleep 0.2
done

ip link set wlan0 up 2>/dev/null || true
for d in /sys/class/rfkill/*; do
	[ -d "$d" ] || continue
	echo 1 > "$d/state" 2>/dev/null || true
done
rfkill unblock all >/dev/null 2>&1 || true

if [ -x /usr/local/sbin/vince-wifi-tune.sh ]; then
	/usr/local/sbin/vince-wifi-tune.sh || true
fi

klog "vince-diag: wlan=$(ls /sys/class/net 2>/dev/null | tr '\n' ' ') mac=$(cat /sys/class/net/wlan0/address 2>/dev/null)"
exit 0
