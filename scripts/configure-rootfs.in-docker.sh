#!/usr/bin/env bash
# Runs as root inside docker. See scripts/configure-rootfs.sh.
set -euo pipefail
ROOTFS=/rootfs
OVERLAY=/work/rootfs-overlay

echo vince > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost vince
::1       localhost ip6-localhost ip6-loopback
EOF

cat > "$ROOTFS/etc/fstab" <<'EOF'
/dev/disk/by-partlabel/userdata  /  ext4  defaults,noatime  0  1
tmpfs  /tmp   tmpfs  defaults,nodev,nosuid  0  0
tmpfs  /run   tmpfs  defaults,nodev,nosuid  0  0
EOF

if [[ -d "$OVERLAY" ]]; then
	# usr-merge: /lib -> usr/lib. Never rsync overlay/lib onto that symlink.
	apk add -q rsync >/dev/null
	rsync -a --exclude /lib "$OVERLAY"/ "$ROOTFS"/
	if [[ -d "$OVERLAY/lib/firmware" ]]; then
		mkdir -p "$ROOTFS/usr/lib/firmware"
		rsync -a "$OVERLAY/lib/firmware/" "$ROOTFS/usr/lib/firmware/"
	fi
	if [[ -d "$OVERLAY/lib/modules" ]]; then
		mkdir -p "$ROOTFS/usr/lib/modules"
		rsync -a "$OVERLAY/lib/modules/" "$ROOTFS/usr/lib/modules/"
	fi
fi
rm -f "$ROOTFS/etc/vince-root-password" "$ROOTFS/etc/vince-root-password.example"
chmod 755 "$ROOTFS/usr/local/sbin/"* 2>/dev/null || true

rm -f "$ROOTFS/etc/systemd/system/multi-user.target.wants/gemini-resize-root.service"
rm -f "$ROOTFS/etc/systemd/system/gemini-resize-root.service"
rm -f "$ROOTFS/usr/local/sbin/gemini-fb-ui.py" \
	"$ROOTFS/usr/local/sbin/gemini-gnome-setup.sh" \
	"$ROOTFS/usr/local/sbin/gemini-resize-root.sh" \
	"$ROOTFS/usr/local/sbin/usb-gadget-rndis.sh"

install -d "$ROOTFS/etc/systemd/system/getty.target.wants"
install -d "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sfn /lib/systemd/system/serial-getty@.service \
	"$ROOTFS/etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service"
ln -sfn /lib/systemd/system/ssh.service \
	"$ROOTFS/etc/systemd/system/multi-user.target.wants/ssh.service"
ln -sfn /lib/systemd/system/multi-user.target \
	"$ROOTFS/etc/systemd/system/default.target"
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/gdm.service"
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/gdm3.service"
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/display-manager.service"
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/usb-gadget-rndis.service"
ln -sfn /dev/null "$ROOTFS/etc/systemd/system/getty@tty1.service"
rm -f "$ROOTFS/etc/systemd/system/getty.target.wants/getty@tty1.service"

if [[ -d /work/firmware/vince/gpu ]]; then
	install -d "$ROOTFS/lib/firmware/qcom/msm8953/xiaomi/vince"
	cp -a /work/firmware/vince/gpu/. "$ROOTFS/lib/firmware/qcom/msm8953/xiaomi/vince/" 2>/dev/null || true
fi
if [[ -d /work/firmware/vince/wcnss ]]; then
	install -d "$ROOTFS/lib/firmware/qcom"
	cp -a /work/firmware/vince/wcnss/. "$ROOTFS/lib/firmware/qcom/" 2>/dev/null || true
	# qcom_wcnss_pil request_firmware("wcnss.mdt") — not qcom/wcnss.mdt
	for f in /work/firmware/vince/wcnss/wcnss.*; do
		[[ -f "$f" ]] || continue
		ln -sfn "qcom/$(basename "$f")" "$ROOTFS/lib/firmware/$(basename "$f")"
	done
fi
if [[ -d /work/firmware/vince/wlan ]]; then
	install -d "$ROOTFS/lib/firmware/wlan/prima"
	cp -a /work/firmware/vince/wlan/. "$ROOTFS/lib/firmware/wlan/" 2>/dev/null || true
fi
if [[ -d /work/out/modules/lib/modules ]]; then
	install -d "$ROOTFS/lib/modules"
	cp -a /work/out/modules/lib/modules/. "$ROOTFS/lib/modules/"
fi

# HUD/NetworkManager scan needs wpa_supplicant; gemini copy may omit it.
# Package installs happen in scripts/chroot-apt.sh (qemu). Alpine has no apt.

PW="${VINCE_ROOT_PASSWORD:-}"
if [[ -z "$PW" && -f /work/rootfs-overlay/etc/vince-root-password ]]; then
	PW="$(tr -d '\n' </work/rootfs-overlay/etc/vince-root-password)"
fi
if [[ -n "$PW" ]]; then
	HASH="$(openssl passwd -6 "$PW")"
	awk -v h="$HASH" -F: 'BEGIN{OFS=":"} $1=="root"{$2=h} {print}' \
		"$ROOTFS/etc/shadow" > "$ROOTFS/etc/shadow.new"
	mv "$ROOTFS/etc/shadow.new" "$ROOTFS/etc/shadow"
	chmod 640 "$ROOTFS/etc/shadow"
else
	echo "warn: no VINCE_ROOT_PASSWORD; serial autologin still works"
fi

echo "==> configured vince rootfs"
du -sh "$ROOTFS"
cat "$ROOTFS/etc/hostname"
