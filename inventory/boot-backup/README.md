# Boot image backups

**Language:** English | [简体中文](README.zh-CN.md)

Save known-good `boot.img` files here before flashing a new kernel. Images are gitignored.

Example restore:

```bash
python3 scripts/fb-usb.py flash boot inventory/boot-backup/boot-lineage.img
python3 scripts/fb-usb.py reboot
```

The stock dump from this unit also lives at `backup/vince/boot.img` (gitignored).
