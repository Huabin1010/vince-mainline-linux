**语言：** [English](../linux-7.0-bringup.md) | 简体中文

# Linux 7.0 第一版内核（vince）

记录时间：2026-08-30。  
机器：Xiaomi Redmi 5 Plus（`vince`，MSM8953 / Snapdragon 625）。  
本版目标：**编出可 `fastboot boot` 的 `boot.img`**。成功判据是主机出现 CDC ACM `0525:a4a7`，initramfs 在 USB 串口说话。显示 / Wi-Fi 不在第一刀里。

## 基线

| 项目 | 值 |
|------|-----|
| 内核树 | [msm8953-mainline/linux](https://github.com/msm8953-mainline/linux) **`v7.0.9-r0`** |
| DTB | `msm8953-xiaomi-vince.dtb` |
| boot.img | Android **v0**，`kernel@0x80008000`，`ramdisk@0x84000000`，**pagesize 2048** |
| 存储 | eMMC `sdhc_1`（`7824900.sdhci`） |
| USB | `g_serial`，`dr_mode=peripheral` |
| VA | **39-bit**（A53；defconfig 52-bit 不能启动） |
| 关掉 | mpss / wcnss / camss / sound（缺固件会卡 USB） |

ramdisk 不用 pmOS 默认的 `0x81000000`。gemini 上 7.0 `Image` 约 40 MiB，会盖掉 +16 MiB 处的 ramdisk。

## 怎么编

```bash
./scripts/setup-deps.sh
./scripts/setup-kernel.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
```

检查：

```text
ANDROID! v0  kernel@0x80008000  ramdisk@0x84000000  tags@0x80000100  pagesize=2048
```

## 怎么试

先备份现网 boot（TWRP `dd`，LK 没有 `fastboot fetch`）：

```bash
./scripts/backup-device.sh
```

然后 **不要 flash**：

```bash
fastboot boot out/boot.img
```

主机：

```bash
screen /dev/ttyACM0 115200
```

没有 userdata 上的 Ubuntu 时，initramfs 会停在「找盘」，但 USB 串口应仍有 `initramfs: alive`。那也算第一刀内核活了。

面板要 **lk2nd** 才能把 `xiaomi,vince-panel` 换成五块屏之一。第一版不装 lk2nd，屏可以继续停在 LK 画面。

## 不要再踩的坑

1. `--base` 必须 `0x80000000`。
2. pagesize 是 **2048**，不是 gemini/ginkgo 的 4096。
3. ramdisk 不要放在 +16 MiB。
4. 不要 `nowatchdog`。
5. 不要 configfs 和 `g_serial` 抢 UDC。
6. 不要刷 ginkgo 的 dtbo/vbmeta。
7. 不要加 `qcom,pshold` / IMEM（gemini 因此 ACM 空）。
