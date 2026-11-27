#!/usr/bin/env bash
# Build xz cpio initramfs: static /init + rootfs-overlay + vince-status HUD.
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

	for f in display-unblank.sh vince-wifi-connect.sh reboot-fastboot vince-wlan-mac.sh vince-wlan-prep.sh vince-docker-prep.sh vince-wlan-start.sh vince-gpu-libs.sh vince-wifi-tune.sh vince-wifi-watchdog.sh; do
		if [[ -f "$STAGING/overlay/usr/local/sbin/$f" ]]; then
			chmod 755 "$STAGING/overlay/usr/local/sbin/$f"
		fi
	done

	echo "==> Compiling static aarch64 reboot-bootloader"
	"$CC" -static -Os -Wall -Wextra \
		-o "$STAGING/overlay/usr/local/sbin/reboot-bootloader" \
		"$ROOT/initramfs/reboot-bootloader.c"
	chmod 755 "$STAGING/overlay/usr/local/sbin/reboot-bootloader"

	echo "==> Compiling static aarch64 vince-status HUD (CPU fb0 fallback)"
	"$CC" -static -Os -s -Wall -Wextra -o \
		"$STAGING/overlay/usr/local/sbin/vince-status" \
		"$ROOT/initramfs/vince-status.c" \
		"$ROOT/initramfs/vince-status-gpu-stub.c" -lpthread -lm
	chmod 755 "$STAGING/overlay/usr/local/sbin/vince-status"
	file "$STAGING/overlay/usr/local/sbin/vince-status"

	GLES_SYS=""
	for d in "$ROOT/out/sysroot-aarch64" \
		"$HOME/Projects/xiaomi-gemini-mainline/out/sysroot-aarch64"; do
		if [[ -f "$d/usr/include/gbm.h" && -f "$d/usr/lib/aarch64-linux-gnu/libGLESv2.so" ]]; then
			GLES_SYS="$d"
			break
		fi
	done
	GLES_INC="$ROOT/out/gles-include"
	if [[ -n "$GLES_SYS" && -d /usr/include/EGL && -d /usr/include/GLES2 ]]; then
		mkdir -p "$GLES_INC"
		ln -sfn /usr/include/EGL "$GLES_INC/EGL"
		ln -sfn /usr/include/GLES2 "$GLES_INC/GLES2"
		ln -sfn /usr/include/KHR "$GLES_INC/KHR"
		echo "==> HUD GBM/GLES2 via $GLES_SYS"
		"$CC" -Os -s -Wall -Wextra \
			-I"$GLES_INC" -I"$GLES_SYS/usr/include" \
			-I"$GLES_SYS/usr/include/libdrm" \
			-L"$GLES_SYS/usr/lib/aarch64-linux-gnu" \
			-Wl,-rpath-link,"$GLES_SYS/usr/lib/aarch64-linux-gnu" \
			-o "$STAGING/overlay/usr/local/sbin/vince-status-gl" \
			"$ROOT/initramfs/vince-status.c" \
			"$ROOT/initramfs/vince-status-gpu.c" \
			-lGLESv2 -lEGL -lgbm -ldrm -lpthread -lm
		chmod 755 "$STAGING/overlay/usr/local/sbin/vince-status-gl"
		file "$STAGING/overlay/usr/local/sbin/vince-status-gl"
	else
		echo "==> HUD GLES skipped (no aarch64 GBM/GLES sysroot)"
	fi

	# g_serial owns the UDC. Do not start configfs RNDIS.
	# serial-getty@ttyGS0 is a full overlay unit (no BindsTo udev).
	# Do not mask it and do not delete the override — a mask left on
	# userdata is what killed ACM login.
	ln -sfn /dev/null "$STAGING/overlay/etc/systemd/system/usb-gadget-rndis.service"
	ln -sfn /etc/systemd/system/serial-getty@ttyGS0.service \
		"$STAGING/overlay/etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service"
	ln -sfn /lib/systemd/system/ssh.service \
		"$STAGING/overlay/etc/systemd/system/multi-user.target.wants/ssh.service" 2>/dev/null || true
	ln -sfn ../display-unblank.service \
		"$STAGING/overlay/etc/systemd/system/sysinit.target.wants/display-unblank.service"
	ln -sfn ../vince-wlan-start.service \
		"$STAGING/overlay/etc/systemd/system/sysinit.target.wants/vince-wlan-start.service"
	ln -sfn ../vince-iptables-legacy.service \
		"$STAGING/overlay/etc/systemd/system/sysinit.target.wants/vince-iptables-legacy.service"
	ln -sfn ../vince-gpu-libs.service \
		"$STAGING/overlay/etc/systemd/system/multi-user.target.wants/vince-gpu-libs.service"
	# Socket-activate docker; do not block multi-user on dockerd.
	rm -f "$STAGING/overlay/etc/systemd/system/multi-user.target.wants/docker.service"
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
		for f in a506_zap.b00 a506_zap.b01 a506_zap.b02; do
			[[ -f "$GPU_FW/$f" ]] && install -m 644 "$GPU_FW/$f" \
				"$dest/msm8953/xiaomi/vince/"
		done
		# adreno_request_fw() loads qcom/a530_pm4.fw (not the vince subdir).
		for f in a530_pm4.fw a530_pfp.fw; do
			[[ -f "$GPU_FW/$f" ]] && install -m 644 "$GPU_FW/$f" "$dest/"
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
	# msm.ko needs these; insmod without them = Unknown symbol drm_sched_*
	# and the panel stays on the LK splash.
	for rel in \
		kernel/drivers/gpu/drm/scheduler/gpu-sched.ko \
		kernel/drivers/gpu/drm/drm_exec.ko \
		kernel/drivers/gpu/drm/drm_gpuvm.ko \
		kernel/drivers/soc/qcom/mdt_loader.ko \
		kernel/drivers/soc/qcom/ubwc_config.ko
	do
		src="$MODDIR/$KVER/$rel"
		[[ -f "$src" ]] || continue
		echo "==> Adding $(basename "$src") (msm dep)"
		install -D -m 644 "$src" "$STAGING/overlay/lib/modules/$KVER/$rel"
	done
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
	# ufw / iptables-legacy needs these xt_* modules (see config/vince.fragment).
	for rel in \
		kernel/net/netfilter/xt_limit.ko \
		kernel/net/netfilter/xt_multiport.ko \
		kernel/net/netfilter/xt_hl.ko \
		kernel/net/netfilter/xt_comment.ko \
		kernel/net/netfilter/xt_state.ko \
		kernel/net/ipv6/netfilter/ip6t_rt.ko \
		kernel/net/ipv6/netfilter/ip6t_hl.ko
	do
		src="$MODDIR/$KVER/$rel"
		[[ -f "$src" ]] || continue
		echo "==> Adding $(basename "$src") (ufw/iptables)"
		install -D -m 644 "$src" "$STAGING/overlay/lib/modules/$KVER/$rel"
	done
fi

# cfg80211 is builtin and looks up regulatory.db before userdata is mounted.
REGDB="$ROOT/rootfs-overlay/lib/firmware/regulatory.db"
if [[ -f "$REGDB" ]]; then
	echo "==> Adding regulatory.db for builtin cfg80211"
	install -d "$STAGING/lib/firmware"
	install -m 644 "$REGDB" "$STAGING/lib/firmware/regulatory.db"
	[[ -f "${REGDB}.p7s" ]] && install -m 644 "${REGDB}.p7s" "$STAGING/lib/firmware/regulatory.db.p7s"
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
) | xz -9 -T0 --check=crc32 >"$IMAGE"

ls -lh "$IMAGE"
