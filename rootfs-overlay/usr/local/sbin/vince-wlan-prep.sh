#!/bin/sh
# Stage persist WLAN MAC + calibrated NV *before* qcom_wcnss_ctrl / wcn36xx.
# Lineage wcnss-service did this from persist. Do not put MAC blobs in git.
# persist:/wlan_mac.bin is 4 concatenated 6-byte addrs (Xiaomi).
set -eu

MNT=/mnt/persist-wlan
DEST=/lib/firmware/wlan
LOG=/var/log/vince-wlan-prep.log
mkdir -p "$DEST/prima" "$MNT" "$(dirname "$LOG")"

log() { echo "$(date -Is 2>/dev/null || date) $*" >>"$LOG"; }

persist_dev=""
for d in /dev/disk/by-partlabel/persist /dev/mmcblk0p26; do
	[ -e "$d" ] || continue
	persist_dev=$d
	break
done
if [ -z "$persist_dev" ]; then
	log "no persist block device"
	exit 0
fi

need_umount=0
if [ ! -f "$MNT/wlan_mac.bin" ]; then
	if mountpoint -q "$MNT" 2>/dev/null; then
		:
	elif mount -o ro "$persist_dev" "$MNT" 2>/dev/null; then
		need_umount=1
	else
		log "persist mount failed ($persist_dev)"
		exit 0
	fi
fi

if [ -s "$MNT/wlan_mac.bin" ]; then
	tmp=$DEST/mac.bin.tmp
	dd if="$MNT/wlan_mac.bin" of="$tmp" bs=6 count=1 status=none 2>/dev/null || \
		dd if="$MNT/wlan_mac.bin" of="$tmp" bs=6 count=1 2>/dev/null || true
	sz=$(wc -c <"$tmp" 2>/dev/null | tr -d ' \n' || echo 0)
	if [ "$sz" = 6 ]; then
		mv -f "$tmp" "$DEST/mac.bin"
		sync "$DEST/mac.bin" 2>/dev/null || sync
		log "staged mac.bin from $persist_dev $(od -An -tx1 "$DEST/mac.bin" | tr -s ' ')"
	else
		log "mac.bin tmp size '$sz'"
		rm -f "$tmp"
	fi
else
	log "persist wlan_mac.bin missing on $persist_dev"
fi

nv=""
for c in \
	"$MNT/wifi_bin/good/WCNSS_qcom_wlan_nv.bin" \
	"$MNT/WCNSS_qcom_wlan_nv.bin" \
	"$MNT/wifi_bin/plus/WCNSS_qcom_wlan_nv.bin"
do
	if [ -s "$c" ]; then
		nv=$c
		break
	fi
done
if [ -n "$nv" ]; then
	cp -f "$nv" "$DEST/prima/WCNSS_qcom_wlan_nv.bin" 2>/dev/null || true
	log "NV from $nv"
fi

if [ "$need_umount" = 1 ]; then
	umount "$MNT" 2>/dev/null || true
fi
exit 0
