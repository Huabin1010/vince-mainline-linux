# Pre-flash backups

**Language:** English | [简体中文](README.zh-CN.md)

Vince LK has no `fastboot fetch`. Dump `boot` from TWRP. Images are gitignored.

```bash
./scripts/backup-device.sh
fastboot flash boot backup/vince/boot.img
```
