#!/usr/bin/env bash
# Minimal Ubuntu arm64 rootfs for vince. Copies the already-bootstrapped
# gemini tree (same suite) and applies vince overlay. Needs docker (no sudo).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/out/rootfs}"
SRC="${SRC:-$ROOT/../xiaomi-gemini-mainline/out/rootfs}"
SUITE="${SUITE:-resolute}"
MIRROR="${MIRROR:-http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports}"

if [[ "${FORCE:-}" == "1" ]]; then
	echo "==> FORCE=1: replacing $ROOTFS"
	rm -rf "$ROOTFS"
fi

if [[ -d "$ROOTFS/usr/lib/systemd/systemd" || -d "$ROOTFS/lib/systemd/systemd" ]]; then
	echo "Rootfs already exists at $ROOTFS (FORCE=1 to rebuild)"
	exit 0
fi

if [[ -d "$SRC/bin" ]]; then
	echo "==> Copying Ubuntu tree from $SRC"
	mkdir -p "$ROOTFS"
	# Preserve numeric owners: run rsync as root in docker.
	docker run --rm \
		-v "$SRC:/src:ro" \
		-v "$ROOTFS:/dst" \
		alpine:3.21 \
		sh -c 'apk add -q rsync >/dev/null && rsync -a --numeric-ids /src/ /dst/'
	echo "==> Done copy: $ROOTFS"
	docker run --rm -v "$ROOTFS:/dst:ro" alpine:3.21 du -sh /dst
	exit 0
fi

echo "==> no gemini rootfs; debootstrap $SUITE arm64 (docker)"
mkdir -p "$ROOTFS"
docker run --rm --privileged \
	-v "$ROOTFS:/dst" \
	-v /usr/bin/qemu-aarch64-static:/usr/bin/qemu-aarch64-static:ro \
	ubuntu:24.04 \
	bash -c "set -euo pipefail
		apt-get update -qq
		DEBIAN_FRONTEND=noninteractive apt-get install -y -qq debootstrap qemu-user-static
		debootstrap --arch=arm64 --variant=minbase $SUITE /dst $MIRROR
		chroot /dst apt-get update
		chroot /dst apt-get install -y --no-install-recommends \
			systemd systemd-sysv openssh-server sudo \
			iproute2 iputils-ping kmod udev ca-certificates e2fsprogs
	"
du -sh "$ROOTFS"
