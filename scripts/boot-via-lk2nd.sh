#!/usr/bin/env bash
# Vince must go through lk2nd. Stock Xiaomi LK cannot keep mainline alive
# (no panel select, KPSS watchdog left running → BITE back to fastboot).
#
# Do NOT flash. Two ram-boots from stock fastboot:
#   1) this script loads lk2nd
#   2) you run: fastboot boot out/boot.img
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LK2ND="${LK2ND:-$ROOT/out/lk2nd-msm8953.img}"
BOOTIMG="${BOOTIMG:-$ROOT/out/boot.img}"

[[ -f "$LK2ND" ]] || { echo "missing $LK2ND" >&2; exit 1; }
[[ -f "$BOOTIMG" ]] || { echo "missing $BOOTIMG — run scripts/build-bootimg.sh" >&2; exit 1; }

echo "Waiting for stock fastboot (18d1:d00d)..."
fastboot devices
echo
echo "==> ram-boot lk2nd (does not flash)"
fastboot boot "$LK2ND"
echo
echo "Phone should show lk2nd / vibrate, then USB fastboot comes back."
echo "When 'fastboot devices' sees it again, run:"
echo
echo "  fastboot boot $BOOTIMG"
echo
echo "Success: host gets CDC ACM 0525:a4a7  (not 18d1:d00d)."
echo "If you land in fastboot again, you booted from stock LK, not lk2nd."
