# 主机 USB 说明

**语言：** [English](README.md) | 简体中文

Vince 日常控制台是 USB **CDC ACM**（`0525:a4a7`，`/dev/ttyACM0`），不是 RNDIS。这里没有 ginkgo 那种 `192.168.7.2` 的 NetworkManager 片段。

## 必须用 USB 2.0

Vince 是 **骁龙 625（MSM8953）**。主机 **USB 3.x** 和这颗 LK 兼容性极差（ACK 丢失、AMD xHCI 上 `fastboot` 卡在 `usbfs`）。刷机和 ACM **只用 USB 2.0**（USB 2.0 口/Hub，High Speed 480 Mbit/s）。不要插 SuperSpeed 口。

USB 2.0 上官方 `fastboot`（platform-tools **r28**）就能对小米 Hub **`18d1:d00d`** 说话，并自动拆 sparse userdata。`scripts/fb-usb.py` 只给卡在 USB 3.0 上的主机备用。

```bash
fastboot devices
fastboot flash boot out/boot.img
```

小米 Hub 已经枚举时，不要对着另一条总线上的 Google `fastboot` 刷机。
