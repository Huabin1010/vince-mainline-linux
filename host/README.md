# Host USB notes

**Language:** English | [简体中文](README.zh-CN.md)

Vince day-to-day console is USB **CDC ACM** (`0525:a4a7`, `/dev/ttyACM0`), not RNDIS. There is no NetworkManager snippet here like ginkgo's `192.168.7.2` gadget.

LK fastboot is Xiaomi Hub **`18d1:d00d`**. Use:

```bash
python3 scripts/fb-usb.py devices
python3 scripts/fb-usb.py flash boot out/boot.img
```

Do not use the Google `fastboot` binary against a different bus while the Xiaomi hub is enumerated.
