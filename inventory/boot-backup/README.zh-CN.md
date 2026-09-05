# boot 镜像备份

**语言：** [English](README.md) | 简体中文

刷新内核之前，把能用的 `boot.img` 放这里。镜像不入库。

恢复示例：

```bash
python3 scripts/fb-usb.py flash boot inventory/boot-backup/boot-lineage.img
python3 scripts/fb-usb.py reboot
```

本机原厂 dump 也在 `backup/vince/boot.img`（不入库）。
