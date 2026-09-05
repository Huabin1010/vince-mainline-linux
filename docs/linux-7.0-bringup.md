**Language:** English | [简体中文](zh-CN/linux-7.0-bringup.md)

# Linux 7.0 first kernel (vince)

Date: 2026-08-30.  
Device: Xiaomi Redmi 5 Plus (`vince`, MSM8953).  
Goal: a `boot.img` that can be `fastboot boot`'d. Success is CDC ACM `0525:a4a7` and initramfs talking on USB serial. Display / Wi-Fi are out of scope for this cut.

Kernel: [msm8953-mainline/linux](https://github.com/msm8953-mainline/linux) tag **`v7.0.9-r0`**.  
boot.img v0, `kernel@0x80008000`, `ramdisk@0x84000000`, **pagesize 2048**, 39-bit VA.

```bash
./scripts/setup-kernel.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
fastboot boot out/boot.img
```
