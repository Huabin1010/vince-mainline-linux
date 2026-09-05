**Language:** English | [简体中文](zh-CN/bringup-plan-linux-7.0.md)

# Linux 7.0 bring-up plan (vince)

Kernel: msm8953-mainline **v7.0.9-r0**. Flash **boot** only; Ubuntu on userdata.

1. Never overwrite the only working boot until `fastboot boot` works.
2. First cut: eMMC userdata + USB serial + dmesg.
3. Panel / touch / Wi-Fi later. Five panels need lk2nd.

See the Chinese original for the full checklist.
