#!/usr/bin/env bash
# qemu-chroot into the arm64 rootfs and install Mesa, iperf3, iw, NTP.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/out/rootfs}"

[[ -d "$ROOTFS/bin" ]] || { echo "rootfs missing — run scripts/build-rootfs.sh first" >&2; exit 1; }

HOST_DATE="$(date -u +'%Y-%m-%d %H:%M:%S')"

docker run --rm --privileged \
	-e DEBIAN_FRONTEND=noninteractive \
	-e HOST_DATE="$HOST_DATE" \
	-v "$ROOTFS:/rootfs" \
	ubuntu:24.04 \
	bash -c 'set -euo pipefail
		apt-get update -qq
		DEBIAN_FRONTEND=noninteractive apt-get install -y -qq qemu-user-static
		cp -a /usr/bin/qemu-aarch64-static /rootfs/usr/bin/qemu-aarch64-static
		mount -t proc proc /rootfs/proc
		mount -t sysfs sysfs /rootfs/sys
		mount --bind /dev /rootfs/dev
		mount --bind /dev/pts /rootfs/dev/pts || true
		cp /etc/resolv.conf /rootfs/etc/resolv.conf
		QEMU=/usr/bin/qemu-aarch64-static
		chroot /rootfs $QEMU /bin/date -u -s "$HOST_DATE" >/dev/null || true
		chroot /rootfs $QEMU /usr/bin/apt-get -o Acquire::ForceIPv4=true update
		chroot /rootfs $QEMU /usr/bin/apt-get -o Acquire::ForceIPv4=true install -y --no-install-recommends \
			wpasupplicant iw wireless-regdb iperf3 \
			iputils-ping iproute2 ca-certificates curl python3 \
			systemd-timesyncd \
			libegl1 libgles2 libgbm1 libdrm2 mesa-libgallium \
			libnl-3-200 libnl-genl-3-200 libnl-route-3-200 libpcsclite1
		chroot /rootfs $QEMU /bin/systemctl enable systemd-timesyncd.service || true
		umount /rootfs/dev/pts 2>/dev/null || true
		umount /rootfs/dev /rootfs/proc /rootfs/sys || true
		rm -f /rootfs/usr/bin/qemu-aarch64-static
	'

echo "==> chroot-apt done"
docker run --rm -v "$ROOTFS:/dst:ro" alpine:3.21 du -sh /dst
