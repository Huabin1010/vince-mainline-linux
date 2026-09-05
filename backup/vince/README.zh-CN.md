# 刷机前备份

**语言：** [English](README.md) | 简体中文

Vince 是 LK，没有 `fastboot fetch`。在 TWRP 里 `dd` boot。

```bash
./scripts/backup-device.sh
```

镜像文件不入库。恢复：

```bash
fastboot flash boot backup/vince/boot.img
fastboot reboot
```
