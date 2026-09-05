#!/usr/bin/env bash
# Flash 7.0 boot.img. Confirm first. Prefer fastboot boot during bring-up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOTIMG="${BOOTIMG:-$ROOT/out/boot.img}"

export PATH="$HOME/.local/bin:$PATH"

[[ -f "$BOOTIMG" ]] || { echo "missing $BOOTIMG — run scripts/build-bootimg.sh" >&2; exit 1; }

echo "==> Device:"
fastboot devices || true

echo ""
echo "Vince uses LK (no dtbo/vbmeta). This replaces the boot partition."
echo "During bring-up prefer:  fastboot boot $BOOTIMG"
echo "Press Ctrl+C to abort, Enter to flash..."
read -r _

if fastboot devices | grep -q .; then
	echo "==> Flashing via fastboot"
	fastboot flash boot "$BOOTIMG"
	fastboot reboot
	exit 0
fi

echo "error: no fastboot device" >&2
exit 1
