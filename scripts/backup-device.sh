#!/usr/bin/env bash
# Backup boot (and optional recovery) over fastboot/adb. Images are gitignored.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/backup/vince"
mkdir -p "$DEST"

export PATH="$HOME/.local/bin:$PATH"

echo "==> Saving device info"
{
	date -Is
	fastboot getvar product 2>&1 || true
	fastboot getvar unlocked 2>&1 || true
	fastboot getvar version-bootloader 2>&1 || true
} | tee "$DEST/device-info.txt"

if adb devices | grep -q recovery; then
	echo "==> Dumping boot via TWRP"
	adb shell dd if=/dev/block/bootdevice/by-name/boot of=/tmp/boot.img
	adb pull /tmp/boot.img "$DEST/boot.img"
	adb shell cat /proc/cmdline > "$DEST/cmdline.txt" || true
	adb shell cat /proc/partitions > "$DEST/partitions.txt" || true
	echo "saved $DEST/boot.img"
	exit 0
fi

echo "No TWRP adb. Enter recovery and re-run, or copy boot with:"
echo "  adb shell dd if=/dev/block/bootdevice/by-name/boot of=/sdcard/boot.img"
exit 1
