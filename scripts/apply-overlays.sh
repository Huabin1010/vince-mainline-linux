#!/usr/bin/env bash
# Copy local DTS overlay into the kernel tree (gemini/ginkgo pattern).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

OVERLAY="$ROOT/overlays/linux"
DTS_DIR="$KERNEL_SRC/arch/arm64/boot/dts/qcom"
VINCE="$DTS_DIR/msm8953-xiaomi-vince.dts"
LOCAL="msm8953-xiaomi-vince-local.dtsi"

[[ -d "$KERNEL_SRC" ]] || { echo "error: kernel source missing at $KERNEL_SRC" >&2; exit 1; }
[[ -f "$VINCE" ]] || { echo "error: missing $VINCE" >&2; exit 1; }

echo "==> Applying vince DTS overlay"
install -m 644 "$OVERLAY/arch/arm64/boot/dts/qcom/$LOCAL" "$DTS_DIR/$LOCAL"

if ! grep -q "$LOCAL" "$VINCE"; then
	printf '\n#include "%s"\n' "$LOCAL" >> "$VINCE"
fi

echo "    included: $LOCAL"
