#!/usr/bin/env bash
# Hostname, fstab, overlay, firmware, modules, root password for vince.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/out/rootfs}"

[[ -d "$ROOTFS/bin" ]] || { echo "rootfs missing — run scripts/build-rootfs.sh first" >&2; exit 1; }

docker run --rm \
	-e VINCE_ROOT_PASSWORD \
	-v "$ROOT:/work:ro" \
	-v "$ROOTFS:/rootfs" \
	alpine:3.21 \
	sh -c 'apk add -q bash openssl >/dev/null && bash /work/scripts/configure-rootfs.in-docker.sh'

if [[ "${SKIP_CHROOT_APT:-}" == "1" ]]; then
	echo "==> SKIP_CHROOT_APT=1 (minimal rootfs, no Mesa/iperf3)"
else
	"$ROOT/scripts/chroot-apt.sh"
fi
