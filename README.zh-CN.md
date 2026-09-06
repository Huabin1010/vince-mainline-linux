# vince-mainline-linux

**语言：** [English](README.md) | 简体中文

小米 **红米 5 Plus**（代号 **vince**，高通 **MSM8953 / Snapdragon 625**）的主线 Linux 适配仓库。

本仓库编译 Linux 7.0（[msm8953-mainline](https://github.com/msm8953-mainline/linux) tag `v7.0.9-r0`）+ Ubuntu 26.04 arm64 rootfs，并刷到手机上。这 **不是** AOSP。Ubuntu 放在 **userdata**。日常更新内核只刷 **boot**。

Vince 走 **LK**（和 gemini 同类，不是 ginkgo 的 ABL）。DTB 打在 `boot.img` 里，**没有** 空 dtbo / vbmeta 步骤。存储是 **eMMC**。`pagesize=2048`，`--base 0x80000000`。boot 分区上限 **16 MiB**。多面板要 **lk2nd**。

测试机上：CPU HUD（Wi-Fi、背光、CPU/内存）、USB ACM 控制台、WCN3660B（`wcn36xx`）。

| 阶段 | 目标 | 状态 |
|------|------|------|
| P0 | 设备盘点 + 上游调研 | 完成 |
| P1 | Linux 7.0 + `boot.img` | 完成 |
| P2 | eMMC rootfs + USB 串口 | 完成（`g_serial` ACM `0525:a4a7`） |
| P3 | DRM / TD4310 EBBG 显示 | 完成（1080×2160；HUD 占屏） |
| P4 | 触控 Synaptics Lansi @ 0x70 | DTS 已写；HUD 点选未验证 |
| P5 | Wi-Fi WCN3660B / `wcn36xx` | HUD 扫描 + NetworkManager |
| P6 | GPU Adreno 506 | 固件已抽出；GPU 节点仍关掉 |
| P7 | GNOME | 未开始 |
| P8 | Docker Engine | 手机上已装包；NAT 内核等刷 boot |

**刷机：** [中文教程](docs/zh-CN/flash-guide.md) · [English](docs/flash-guide.md)

硬件说明和 bring-up 记录在 [`docs/zh-CN/`](docs/zh-CN/README.md)。英文默认文档在 [`docs/`](docs/README.md)。

## 这不是 gemini / ginkgo

旁边的仓库：

- [gemini-mainline-linux](https://github.com/Huabin1010/gemini-mainline-linux) — 小米 5（MSM8996，LK，UFS）
- [ginkgo-mainline-linux](https://github.com/Huabin1010/ginkgo-mainline-linux) — Redmi Note 8（SM6125，ABL，eMMC + vbmeta）

**不要**把 ginkgo 的 `dtbo` / `vbmeta` 刷到 vince，也 **不要**把 gemini 的镜像刷过来。

## 快速开始

```bash
./scripts/setup-deps.sh
./scripts/setup-kernel.sh
./scripts/fetch-references.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
```

进了 LK（**USB 2.0**，`18d1:d00d`）之后日常只刷 boot：

```bash
fastboot flash boot out/boot.img
fastboot reboot
```

骁龙 **625 的 USB 3.x 和这颗 LK 不兼容**，刷机必须 USB 2.0。第一次把 Ubuntu 装到 userdata 才刷 rootfs，见 [刷机教程](docs/zh-CN/flash-guide.md)。

仓库里 **没有** root 密码。放到 gitignore 的 `rootfs-overlay/etc/vince-root-password`（可参考 `.example`），或导出 `VINCE_ROOT_PASSWORD`。

内核源码（`linux/`）和编译产物（`out/`）不进 git。`reference/` 下的社区 clone 也不入库，用 `scripts/fetch-references.sh` 再拉。

## 目录结构

```
config/           内核 config fragment
scripts/          构建、刷机、USB（fb-usb.py）
docs/             英文文档
docs/zh-CN/       中文原稿
firmware/vince/   从设备提取的固件（blob 不入库）
overlays/         编译时打进内核的本地 DTS
rootfs-overlay/   写入 Ubuntu 镜像和 initramfs overlay 的文件
initramfs/        静态 /init + CPU HUD
inventory/        分区笔记（镜像不入库）
backup/vince/     刷机前备份（镜像不入库）
reference/        社区资料（clone 不入库）+ 主线 DTS 摘录
host/             主机 USB 说明（ACM 配件，不是 RNDIS）
```

## 文档

| 主题 | 中文 | English |
|------|------|---------|
| 刷机 | [刷机教程](docs/zh-CN/flash-guide.md) | [flash guide](docs/flash-guide.md) |
| 目录 | [docs/zh-CN/README.md](docs/zh-CN/README.md) | [docs/README.md](docs/README.md) |
| 7.0 第一版 | [linux-7.0-bringup.md](docs/zh-CN/linux-7.0-bringup.md) | [EN](docs/linux-7.0-bringup.md) |
| 适配计划 | [bringup-plan-linux-7.0.md](docs/zh-CN/bringup-plan-linux-7.0.md) | [EN](docs/bringup-plan-linux-7.0.md) |

## 许可证

本仓库的构建脚本和原创文档是 [GPL-2.0-only](LICENSE)，与 Linux 内核相同。设备固件 blob 是专有的，仅供在抽出它们的那台设备上跑 Linux。
