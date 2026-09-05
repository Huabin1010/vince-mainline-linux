#!/usr/bin/env bash
# Flash mainline boot.img + Ubuntu userdata. Wipes Android/Lineage on userdata.
# Does not touch recovery (TWRP). Do not flash dtbo/vbmeta.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOTIMG="${BOOTIMG:-$ROOT/out/boot.img}"
IMAGE="${IMAGE:-$ROOT/out/rootfs.img}"
[[ -f "$IMAGE" ]] || IMAGE="$ROOT/out/rootfs.ext4"

export PATH="$HOME/.local/bin:$PATH"
FBUSB="${FBUSB:-$ROOT/scripts/fb-usb.py}"

[[ -f "$BOOTIMG" ]] || { echo "missing $BOOTIMG" >&2; exit 1; }
[[ -f "$IMAGE" ]] || { echo "missing $IMAGE — run scripts/build-rootfs-image.sh" >&2; exit 1; }

echo "==> flashing boot via fb-usb.py (keeps TWRP on recovery)"
python3 "$FBUSB" flash boot "$BOOTIMG"
echo "==> flashing userdata (WIPES Lineage / Android data)"
python3 "$FBUSB" flash userdata "$IMAGE"
echo "==> reboot"
python3 "$FBUSB" reboot
echo "Wait for CDC ACM 0525:a4a7. serial: screen /dev/ttyACM0 115200"
echo "root autologin on ttyGS0. password file: rootfs-overlay/etc/vince-root-password"
