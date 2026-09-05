#!/usr/bin/env bash
# Persistent Vince install: lk2nd in boot, mainline boot.img behind it.
# Must run from stock Xiaomi fastboot first. Do not flash boot.img from stock LK.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LK2ND="${LK2ND:-$ROOT/out/lk2nd-msm8953.img}"
BOOTIMG="${BOOTIMG:-$ROOT/out/boot.img}"
SERIAL="${SERIAL:-}"

export PATH="$HOME/.local/bin:$PATH"

[[ -f "$LK2ND" ]] || { echo "missing $LK2ND" >&2; exit 1; }
[[ -f "$BOOTIMG" ]] || { echo "missing $BOOTIMG" >&2; exit 1; }

fb() {
	if [[ -n "$SERIAL" ]]; then
		fastboot -s "$SERIAL" "$@"
	else
		fastboot "$@"
	fi
}

wait_fastboot() {
	local i
	for i in $(seq 1 40); do
		if fb devices 2>/dev/null | grep -q fastboot; then
			return 0
		fi
		sleep 1
	done
	return 1
}

echo "==> fastboot devices"
fb devices -l

if ! fb devices 2>/dev/null | grep -q fastboot; then
	echo "error: no fastboot device" >&2
	exit 1
fi

if [[ -z "$SERIAL" ]]; then
	SERIAL="$(fb devices | awk '/fastboot/{print $1; exit}')"
	echo "    serial $SERIAL"
fi

echo "==> Flash lk2nd to boot (replaces TWRP/Android boot)"
fb flash boot "$LK2ND"
echo "==> Reboot into lk2nd (USB will drop, wait for fastboot to come back)"
fb reboot || true

sleep 3
if ! wait_fastboot; then
	echo "lk2nd fastboot not seen. Hold Volume Down while it boots, then rerun:" >&2
	echo "  SERIAL=$SERIAL $0 --skip-lk2nd" >&2
	exit 2
fi

echo "==> Flash mainline boot.img via lk2nd (stored after lk2nd, does not overwrite it)"
fb flash boot "$BOOTIMG"
echo "==> Reboot into Linux 7.0"
fb reboot || true
echo "Done. Host should get CDC ACM 0525:a4a7 in a few seconds."
echo "  screen /dev/ttyACM0 115200"
