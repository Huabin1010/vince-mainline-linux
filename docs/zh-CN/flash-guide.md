**语言：** [English](../flash-guide.md) | 简体中文

# 刷机教程（红米 5 Plus / vince）

只适用于 **红米 5 Plus**（代号 **vince**，MSM8953）。不要把这些镜像刷到别的手机上。不要把 [ginkgo](https://github.com/Huabin1010/ginkgo-mainline-linux) 的 `dtbo` / `vbmeta` 或 [gemini](https://github.com/Huabin1010/gemini-mainline-linux) 的镜像刷到 vince。

需要 **已解锁** 的 bootloader。刷 **userdata** 会清掉 Android 和该分区上的全部数据。

Vince 走 **LK**，不是 ABL。设备树打在 `boot.img` 里，**没有** 空 dtbo 步骤。boot 分区上限 **16 MiB**（`16777216` 字节），更大的 `boot.img` 刷不进去。

## 必须用 USB 2.0（骁龙 625）

Vince 是 **MSM8953 / 骁龙 625**。主机走 **USB 3.x**（蓝色 SuperSpeed 口、USB 3  Hub、协商成 SS 的 Type-C 扩展坞）时，和这颗 LK **兼容性极差**：

- 数据发完后收不到 `DATA`/`OKAY`，经常卡在几十 MiB
- AMD USB 3.0 xHCI 上官方 `fastboot` 会卡在 `usbfs`
- 仓库里的 `scripts/fb-usb.py` 只是给这种主机的权宜之计，**不能代替 USB 2.0 口/线**

刷机和 ACM **只用 USB 2.0**：黑色 USB 2.0 口、USB 2.0 Hub，或保持 High Speed（480 Mbit/s）的线。不要插 USB 3.0/3.1/3.2 口。

实测：Windows **USB 2.0** 上官方 `fastboot` 把 2.0 GiB sparse userdata 拆成 5 段约 510 MiB（`Sending sparse 'userdata' 1/5` … `5/5`），约 314 秒全部 `OKAY`。

## 主机工具

这颗 LK 枚举成小米 Hub **`18d1:d00d`**。在 **USB 2.0** 上，官方 Google `fastboot`（和这颗 LK 对话用 platform-tools **r28**）就够：

```bash
fastboot devices
fastboot getvar product            # 必须是 vince
fastboot flash boot out/boot.img
fastboot flash userdata out/rootfs.img   # 第一次安装；会清空 userdata
fastboot reboot
```

`fastboot` 会按 `max-download-size`（这颗 LK 约 510 MiB）自动拆 sparse，不用手拆。

Linux **USB 3.0 AMD xHCI** 主机会卡住时：把线换到 USB 2.0，或用本仓库脚本：

```bash
python3 scripts/fb-usb.py devices
python3 scripts/fb-usb.py getvar product    # 必须是 vince
```

进 LK：关机，然后 **音量减 + 电源**。成功是 USB **`18d1:d00d`**。黑屏或 CDC ACM 配件（`0525:a4a7`）是 Ubuntu，**不是** LK。

如果 `product` 不是 `vince`，停手。

## 第一次安装（会清空 userdata）

```bash
./scripts/setup-deps.sh
./scripts/setup-kernel.sh
cp rootfs-overlay/etc/vince-root-password.example rootfs-overlay/etc/vince-root-password
# 改密码文件，然后：
chmod 600 rootfs-overlay/etc/vince-root-password
./scripts/build-rootfs.sh
./scripts/configure-rootfs.sh
./scripts/build-rootfs-image.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
```

手机进 LK 之后（**USB 2.0**）：

```bash
# 1. Ubuntu → userdata（会擦这个分区）
fastboot flash userdata out/rootfs.img

# 2. 主线内核 + HUD
fastboot flash boot out/boot.img

fastboot reboot
```

## 只更新内核（保留 Ubuntu）

```bash
fastboot flash boot out/boot.img
fastboot reboot
```

除非打算清空，否则 **不要**再刷 userdata。**不要**刷 `recovery`、`dtbo`、`vbmeta`、`aboot`。

从 Ubuntu 里 `reboot bootloader` 经常枚举不出 `d00d`。优先关机再按 **音量减**。

## 开机之后

USB 串口：主机 `/dev/ttyACM0`，配件 `0525:a4a7`。SSH 走 Wi-Fi（HUD 连上网络之后）。仓库里 **没有** root 密码。

厂机 Wi-Fi MAC 在 persist 的 `wlan_mac.bin`。不要把这个 blob 提交进 git。overlay 会在开机时准备 `/lib/firmware/wlan/mac.bin`。

## 恢复旧内核

需要你刷 Linux **之前**备份的 `boot.img`。本仓库示例（文件不入库）：

```bash
fastboot flash boot backup/vince/boot.img
fastboot reboot
```

## 不要做

- 把这些镜像刷到非 vince 设备
- 把 ginkgo 的 `dtbo` / `vbmeta` 刷到 vince
- 把密码或 persist MAC dump 推进 git
- 只为更新 HUD 再刷一遍 userdata
- 让 `boot.img` 超过 16 MiB
- 用 **USB 3.x** 刷机或 ACM（只用 USB 2.0）
