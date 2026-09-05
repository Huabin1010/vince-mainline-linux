#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

TAG="${KERNEL_TAG:-v7.0.9-r0}"
REPO="${KERNEL_REPO:-https://github.com/msm8953-mainline/linux.git}"

if [[ -d "$KERNEL_SRC/.git" ]]; then
	echo "Kernel source already present at $KERNEL_SRC"
	git -C "$KERNEL_SRC" describe --tags --always
	exit 0
fi

echo "==> Cloning $REPO $TAG (shallow)..."
git clone --depth 1 --branch "$TAG" "$REPO" "$KERNEL_SRC"

echo "==> vince DTS:"
ls -la "$KERNEL_SRC/arch/arm64/boot/dts/qcom/msm8953-xiaomi-vince"* \
	"$KERNEL_SRC/arch/arm64/boot/dts/qcom/msm8953-xiaomi-common"* 2>/dev/null || true
