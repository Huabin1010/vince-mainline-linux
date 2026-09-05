#!/usr/bin/env bash
# Clone community trees used for Vince mainline 7.0 (not committed; large).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"
REF="$ROOT/reference"

clone_if_missing() {
	local dest="$1" url="$2" extra=("${@:3}")
	if [[ -d "$dest/.git" ]]; then
		echo "already present: $dest"
		git -C "$dest" describe --tags --always 2>/dev/null || git -C "$dest" rev-parse --short HEAD
		return 0
	fi
	echo "==> Cloning $url -> $dest"
	git clone "${extra[@]}" "$url" "$dest"
}

mkdir -p "$REF"

"$ROOT/scripts/setup-kernel.sh"

clone_if_missing "$REF/lk2nd" \
	https://github.com/msm8953-mainline/lk2nd.git --depth 1

clone_if_missing "$REF/linux-panel-drivers" \
	https://github.com/msm8953-mainline/linux-panel-drivers.git --depth 1 --recurse-submodules

if [[ ! -d "$REF/pmaports/.git" ]]; then
	echo "==> Sparse-cloning pmaports (vince device + msm8953 kernel)"
	git clone --depth 1 --filter=blob:none --sparse \
		https://gitlab.com/postmarketOS/pmaports.git "$REF/pmaports"
	git -C "$REF/pmaports" sparse-checkout set \
		device/community/device-xiaomi-vince \
		device/community/firmware-xiaomi-vince \
		device/community/linux-postmarketos-qcom-msm8953
else
	echo "already present: $REF/pmaports"
fi

mkdir -p "$REF/mainline"
if [[ -f "$KERNEL_SRC/arch/arm64/boot/dts/qcom/msm8953-xiaomi-vince.dts" ]]; then
	# shellcheck source=scripts/env.sh
	source "$ROOT/scripts/env.sh"
	cp -a "$KERNEL_SRC/arch/arm64/boot/dts/qcom/msm8953-xiaomi-vince.dts" \
		"$KERNEL_SRC/arch/arm64/boot/dts/qcom/msm8953-xiaomi-common.dtsi" \
		"$REF/mainline/" 2>/dev/null || true
fi

echo "==> References ready"
ls -ld "$ROOT/linux" "$REF/lk2nd" "$REF/linux-panel-drivers" "$REF/pmaports"
