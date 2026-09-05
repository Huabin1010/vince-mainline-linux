**Language:** English | [简体中文](zh-CN/flash-guide.md)

# Flash guide (Xiaomi Redmi 5 Plus / vince)

This is for **Xiaomi Redmi 5 Plus only** (codename **vince**, MSM8953). Do not flash these images on another phone. Do not flash [ginkgo](https://github.com/Huabin1010/ginkgo-mainline-linux) `dtbo` / `vbmeta` or [gemini](https://github.com/Huabin1010/gemini-mainline-linux) images here.

You need an **unlocked bootloader**. Flashing **userdata** erases Android and everything on that partition.

Vince uses **LK**, not ABL. The device tree is inside `boot.img`. There is **no** `dtbo-empty.img` step. The boot partition is **16 MiB** (`16777216` bytes); a larger `boot.img` will not flash.

## Host tools

This LK enumerates as Xiaomi Hub **`18d1:d00d`**. Stock `fastboot` often binds the Google USB ID on another bus and does nothing. Use the helper in this tree:

```bash
python3 scripts/fb-usb.py devices
python3 scripts/fb-usb.py getvar product    # must be vince
```

Enter LK: power off, then **Volume Down + Power**. Success is USB **`18d1:d00d`**. A black panel or a USB ACM gadget (`0525:a4a7`) is Ubuntu, **not** LK.

If `product` is not `vince`, stop.

## First install (wipes userdata)

```bash
./scripts/setup-deps.sh
./scripts/setup-kernel.sh
cp rootfs-overlay/etc/vince-root-password.example rootfs-overlay/etc/vince-root-password
# edit that file, then:
chmod 600 rootfs-overlay/etc/vince-root-password
./scripts/build-rootfs.sh
./scripts/configure-rootfs.sh
./scripts/build-rootfs-image.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
```

Then, with the phone in LK:

```bash
# 1. Ubuntu → userdata  (ERASES this partition)
python3 scripts/fb-usb.py flash userdata out/rootfs.ext4

# 2. Mainline kernel + HUD
python3 scripts/fb-usb.py flash boot out/boot.img

python3 scripts/fb-usb.py reboot
```

## Kernel-only update (keep Ubuntu)

The phone already runs this rootfs; you only want a new kernel or HUD:

```bash
python3 scripts/fb-usb.py flash boot out/boot.img
python3 scripts/fb-usb.py reboot
```

Do **not** flash userdata again unless you intend to wipe. Do **not** flash `recovery`, `dtbo`, `vbmeta`, or `aboot`.

`reboot bootloader` from Ubuntu often fails to re-enumerate `d00d`. Prefer power off + **Volume Down**.

## After boot

USB serial: host `/dev/ttyACM0`, gadget `0525:a4a7`. SSH is on Wi-Fi after you join a network from the HUD. The root password is **not** in this repo.

Factory Wi-Fi MAC lives in persist `wlan_mac.bin`. Do not copy that blob into git. The overlay stages a local `/lib/firmware/wlan/mac.bin` at boot.

## Restore a previous kernel

You need the `boot.img` you saved **before** flashing Linux. Example from this tree (file is gitignored):

```bash
python3 scripts/fb-usb.py flash boot backup/vince/boot.img
python3 scripts/fb-usb.py reboot
```

## Do not

- Flash these images on a non-vince device
- Flash ginkgo `dtbo` / `vbmeta` onto vince
- Put passwords or persist MAC dumps in git
- Re-flash userdata just to update the HUD
- Exceed the 16 MiB boot partition
