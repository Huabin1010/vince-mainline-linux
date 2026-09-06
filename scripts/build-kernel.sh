#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

JOBS="${JOBS:-$(nproc)}"
FRAGMENT="$ROOT/config/vince.fragment"
MSM_FRAG="$KERNEL_SRC/arch/arm64/configs/msm8953.config"
VINCE_FRAG="$KERNEL_SRC/arch/arm64/configs/xiaomi-vince.config"
DEFCONFIG="${DEFCONFIG:-defconfig}"
OUT="$ROOT/out"

die() { echo "error: $*" >&2; exit 1; }

[[ -d "$KERNEL_SRC" ]] || die "kernel source missing at $KERNEL_SRC (run scripts/setup-kernel.sh)"

command -v "${CROSS_COMPILE}gcc" >/dev/null || die "cross compiler not found; run scripts/setup-deps.sh"

"$ROOT/scripts/apply-overlays.sh"

mkdir -p "$KBUILD_OUTPUT" "$OUT"

cd "$KERNEL_SRC"

if [[ ! -f "$KBUILD_OUTPUT/.config" ]]; then
	echo "==> Initial config: $DEFCONFIG"
	make O="$KBUILD_OUTPUT" "$DEFCONFIG"
fi

MERGE=("$KBUILD_OUTPUT/.config")
[[ -f "$MSM_FRAG" ]] && MERGE+=("$MSM_FRAG")
[[ -f "$VINCE_FRAG" ]] && MERGE+=("$VINCE_FRAG")
[[ -f "$FRAGMENT" ]] && MERGE+=("$FRAGMENT")

echo "==> Merging msm8953 + vince fragments"
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KBUILD_OUTPUT" "${MERGE[@]}"
make O="$KBUILD_OUTPUT" olddefconfig

# A53 cannot boot 52-bit VA. LK is not EFI. Keep USB serial + eMMC built-in.
"$KERNEL_SRC/scripts/config" --file "$KBUILD_OUTPUT/.config" \
	--disable ARM64_VA_BITS_52 --enable ARM64_VA_BITS_39 \
	--disable EFI --disable EFI_STUB --disable EFI_GENERIC_STUB \
	--disable EFI_EARLYCON \
	--enable USB_G_SERIAL --enable U_SERIAL_CONSOLE \
	--enable MMC_SDHCI_MSM --enable EXT4_FS \
	--enable DRM --module DRM_MSM --enable DRM_MSM_MDP5 \
	--enable DRM_MSM_DSI --enable DRM_MSM_DSI_14NM_PHY \
	--disable DRM_MSM_DSI_28NM_PHY \
	--disable DRM_MSM_MDP4 --disable DRM_MSM_DPU \
	--module DRM_PANEL_XIAOMI_TD4310_EBBG_FHDPLUS_E7 \
	--module RMI4_CORE --module RMI4_I2C --enable RMI4_F11 --enable RMI4_F12 \
	--enable DRM_FBDEV_EMULATION --enable BACKLIGHT_QCOM_WLED \
	--enable FRAMEBUFFER_CONSOLE \
	--enable FRAMEBUFFER_CONSOLE_DETECT_PRIMARY \
	--enable FONTS --enable FONT_8x16 \
	--enable QCOM_WDT \
	--enable BATTERY_PMI8994_FG \
	--disable RANDOMIZE_BASE \
	--module NF_NAT --module NF_TABLES --enable NF_TABLES_INET \
	--module NFT_CT --module NFT_NAT --module NFT_MASQ \
	--module NFT_REJECT --module NFT_COMPAT --module NFT_FIB --module NFT_FIB_INET \
	--enable NETFILTER_XTABLES_LEGACY \
	--module IP_NF_IPTABLES_LEGACY --module IP_NF_FILTER --module IP_NF_NAT \
	--module IP_NF_TARGET_MASQUERADE --module NETFILTER_XT_NAT \
	--module NETFILTER_XT_TARGET_MASQUERADE --module NF_CT_NETLINK \
	--module NF_REJECT_IPV4 --module IP_NF_TARGET_REJECT \
	--module NETFILTER_XT_MATCH_LIMIT --module NETFILTER_XT_MATCH_MULTIPORT \
	--module NETFILTER_XT_MATCH_HL --module NETFILTER_XT_MATCH_COMMENT \
	--module NETFILTER_XT_MATCH_STATE \
	--module IP6_NF_MATCH_RT --module IP6_NF_MATCH_HL \
	--module NETFILTER_XT_MATCH_HASHLIMIT --module NETFILTER_XT_MATCH_RECENT \
	--module IP6_NF_TARGET_REJECT
make O="$KBUILD_OUTPUT" olddefconfig

echo "==> Building Image.gz + $DTB_NAME ($JOBS jobs)"
make O="$KBUILD_OUTPUT" -j"$JOBS" Image.gz dtbs modules

cp -f "$KBUILD_OUTPUT/arch/arm64/boot/Image.gz" "$OUT/Image.gz"
cp -f "$KBUILD_OUTPUT/arch/arm64/boot/dts/qcom/$DTB_NAME" "$OUT/$DTB_NAME"

echo "==> Installing modules"
rm -rf "$OUT/modules"
make O="$KBUILD_OUTPUT" INSTALL_MOD_PATH="$OUT/modules" INSTALL_MOD_STRIP=1 modules_install

echo "==> Done"
ls -lh "$OUT/Image.gz" "$OUT/$DTB_NAME"
ls -ld "$OUT/modules/lib/modules/"* 2>/dev/null || true
