#!/usr/bin/env bash
# Build gzip cpio initramfs: static /init + rootfs-overlay + vince-status HUD.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
STAGING="$OUT/initramfs-staging"
IMAGE="$OUT/initramfs.cpio.gz"
INIT_BIN="$OUT/initramfs-init"
CC="${CC:-aarch64-linux-gnu-gcc}"

echo "==> Compiling static aarch64 init"
"$CC" -static -Os -Wall -Wextra -o "$INIT_BIN" "$ROOT/initramfs/init.c"
file "$INIT_BIN"

echo "==> Building initramfs -> $IMAGE"
rm -rf "$STAGING"
mkdir -p "$STAGING"
install -m 755 "$INIT_BIN" "$STAGING/init"
mkdir -p "$STAGING/sbin"
ln -sf ../init "$STAGING/sbin/init"

if [[ -d "$ROOT/rootfs-overlay" ]]; then
	echo "==> Adding rootfs-overlay to initramfs"
	cp -a "$ROOT/rootfs-overlay/." "$STAGING/overlay/"
	rm -f "$STAGING/overlay/etc/vince-root-password"
	mkdir -p "$STAGING/overlay/etc/systemd/system/"{sysinit.target.wants,multi-user.target.wants,getty.target.wants}
	mkdir -p "$STAGING/overlay/usr/local/sbin"

	for f in display-unblank.sh vince-wifi-connect.sh reboot-fastboot vince-wlan-mac.sh vince-wlan-prep.sh; do
		if [[ -f "$STAGING/overlay/usr/local/sbin/$f" ]]; then
			chmod 755 "$STAGING/overlay/usr/local/sbin/$f"
		fi
	done

	echo "==> Compiling static aarch64 reboot-bootloader"
	"$CC" -static -Os -Wall -Wextra \
		-o "$STAGING/overlay/usr/local/sbin/reboot-bootloader" \
		"$ROOT/initramfs/reboot-bootloader.c"
	chmod 755 "$STAGING/overlay/usr/local/sbin/reboot-bootloader"

	echo "==> Compiling static aarch64 vince-status HUD (CPU fb0; no GLES on Vince yet)"
	"$CC" -static -O2 -Wall -Wextra -o \
		"$STAGING/overlay/usr/local/sbin/vince-status" \
		"$ROOT/initramfs/vince-status.c" \
		"$ROOT/initramfs/vince-status-gpu-stub.c" -lpthread -lm
	chmod 755 "$STAGING/overlay/usr/local/sbin/vince-status"
	file "$STAGING/overlay/usr/local/sbin/vince-status"

	# g_serial owns the UDC. Do not start configfs RNDIS.
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/usb-gadget-rndis.service"
	ln -sfn /lib/systemd/system/serial-getty@.service \
		"$STAGING/overlay/etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service"
	ln -sfn /lib/systemd/system/ssh.service \
		"$STAGING/overlay/etc/systemd/system/multi-user.target.wants/ssh.service" 2>/dev/null || true
	ln -sfn ../display-unblank.service \
		"$STAGING/overlay/etc/systemd/system/multi-user.target.wants/display-unblank.service"
	# Own the panel with the HUD. Never start GNOME / GDM / tty1 getty.
	ln -sfn /lib/systemd/system/multi-user.target \
		"$STAGING/overlay/etc/systemd/system/default.target"
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/gdm.service"
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/gdm3.service"
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/display-manager.service"
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/getty@tty1.service"
fi

# Adreno 506 zap: overlay lands on userdata at switch_root; also put a
# copy in initramfs /lib/firmware in case GPU binds before that.
GPU_FW="$ROOT/firmware/vince/gpu"
if [[ -f "$GPU_FW/a506_zap.mdt" ]]; then
	echo "==> Adding Adreno 506 firmware"
	for dest in "$STAGING/overlay/lib/firmware/qcom" "$STAGING/lib/firmware/qcom"; do
		install -d "$dest/msm8953/xiaomi/vince"
		install -m 644 "$GPU_FW/a506_zap.mdt" "$dest/msm8953/xiaomi/vince/"
		for f in a506_zap.b00 a506_zap.b01 a506_zap.b02 a530_pm4.fw a530_pfp.fw; do
			[[ -f "$GPU_FW/$f" ]] && install -m 644 "$GPU_FW/$f" \
				"$dest/msm8953/xiaomi/vince/"
		done
	done
fi

# Panel ko is tiny. msm.ko (~1MiB) stays on userdata — boot is 16MiB.
MODDIR="$OUT/modules/lib/modules"
if [[ -d "$MODDIR" ]]; then
	KVER="$(ls -1 "$MODDIR" | head -1)"
	PANEL_KO="$MODDIR/$KVER/kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko"
	if [[ -f "$PANEL_KO" ]]; then
		echo "==> Adding TD4310 EBBG panel module to overlay"
		install -D -m 644 "$PANEL_KO" \
			"$STAGING/overlay/lib/modules/$KVER/kernel/drivers/gpu/drm/panel/msm8953-generated/panel-xiaomi-td4310-ebbg-fhdplus-e7.ko"
	fi
	RMI_DIR="$MODDIR/$KVER/kernel/drivers/input/rmi4"
	if [[ -f "$RMI_DIR/rmi_core.ko" ]]; then
		echo "==> Adding Synaptics RMI4 touch modules to overlay"
		install -D -m 644 "$RMI_DIR/rmi_core.ko" \
			"$STAGING/overlay/lib/modules/$KVER/kernel/drivers/input/rmi4/rmi_core.ko"
		[[ -f "$RMI_DIR/rmi_i2c.ko" ]] && install -m 644 "$RMI_DIR/rmi_i2c.ko" \
			"$STAGING/overlay/lib/modules/$KVER/kernel/drivers/input/rmi4/"
	fi
	WCNSS_CTRL="$MODDIR/$KVER/kernel/drivers/soc/qcom/wcnss_ctrl.ko"
	if [[ -f "$WCNSS_CTRL" ]]; then
		echo "==> Adding WCNSS ctrl module to overlay"
		install -D -m 644 "$WCNSS_CTRL" \
			"$STAGING/overlay/lib/modules/$KVER/kernel/drivers/soc/qcom/wcnss_ctrl.ko"
	fi
	WCN36XX="$MODDIR/$KVER/kernel/drivers/net/wireless/ath/wcn36xx/wcn36xx.ko"
	if [[ -f "$WCN36XX" ]]; then
		echo "==> Adding wcn36xx module to overlay"
		install -D -m 644 "$WCN36XX" \
			"$STAGING/overlay/lib/modules/$KVER/kernel/drivers/net/wireless/ath/wcn36xx/wcn36xx.ko"
	fi
fi

# PIL looks up /lib/firmware/wcnss.mdt; userdata copy is under qcom/.
if [[ -d "$ROOT/firmware/vince/wcnss" ]]; then
	echo "==> Linking WCNSS firmware names for qcom_wcnss_pil"
	install -d "$STAGING/overlay/lib/firmware"
	for f in "$ROOT/firmware/vince/wcnss"/wcnss.*; do
		[[ -f "$f" ]] || continue
		ln -sfn "qcom/$(basename "$f")" "$STAGING/overlay/lib/firmware/$(basename "$f")"
	done
fi

(
	cd "$STAGING"
	find . -print0 | cpio --null -o --format=newc
) | gzip -9 >"$IMAGE"

ls -lh "$IMAGE"
