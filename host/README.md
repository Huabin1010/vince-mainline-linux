# Host USB notes

**Language:** English | [简体中文](README.zh-CN.md)

Vince day-to-day console is USB **CDC ACM** (`0525:a4a7`, `/dev/ttyACM0`), not RNDIS. There is no NetworkManager snippet here like ginkgo's `192.168.7.2` gadget.

## USB 2.0 only

Vince is **Snapdragon 625 (MSM8953)**. Host **USB 3.x** has a severe compatibility problem with this phone's LK (lost ACKs, `fastboot` stuck in `usbfs` on AMD xHCI). **Use USB 2.0 only** for fastboot and ACM: a USB 2.0 port or hub, High Speed 480 Mbit/s. Do not plug into SuperSpeed ports.

On USB 2.0, stock `fastboot` (platform-tools **r28**) talks to Xiaomi Hub **`18d1:d00d`** and splits sparse userdata itself. `scripts/fb-usb.py` is a fallback when the host is stuck on USB 3.0.

```bash
fastboot devices
fastboot flash boot out/boot.img
```

Do not use the Google `fastboot` binary against a different bus while the Xiaomi hub is enumerated.
