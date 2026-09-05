#!/usr/bin/env bash
# Source this file before building: source scripts/env.sh
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export KBUILD_OUTPUT="${KBUILD_OUTPUT:-$ROOT/out/kernel}"
export PATH="$HOME/.local/bin:$PATH"
# adb/fastboot: ./scripts/switch-android-tools.sh old|new  (Vince LK: prefer old/r28)

export KERNEL_SRC="${KERNEL_SRC:-$ROOT/linux}"
export DTB_NAME="${DTB_NAME:-msm8953-xiaomi-vince.dtb}"
# First bring-up kernel: msm8953-mainline v7.0.9-r0 (Linux 7.0 + Vince DTS/panels).
export KERNEL_REPO="${KERNEL_REPO:-https://github.com/msm8953-mainline/linux.git}"
export KERNEL_TAG="${KERNEL_TAG:-v7.0.9-r0}"
