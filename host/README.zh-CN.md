# 主机 USB 说明

**语言：** [English](README.md) | 简体中文

Vince 日常控制台是 USB **CDC ACM**（`0525:a4a7`，`/dev/ttyACM0`），不是 RNDIS。这里没有 ginkgo 那种 `192.168.7.2` 的 NetworkManager 片段。

LK fastboot 是小米 Hub **`18d1:d00d`**。用：

```bash
python3 scripts/fb-usb.py devices
python3 scripts/fb-usb.py flash boot out/boot.img
```

小米 Hub 已经枚举时，不要对着另一条总线上的 Google `fastboot` 刷机。
