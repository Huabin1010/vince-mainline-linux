**Language:** English | [简体中文](zh-CN/flash-guide.md)

# Flash guide (Xiaomi Redmi 5 Plus / vince)

This is for **Xiaomi Redmi 5 Plus only** (codename **vince**, MSM8953). Do not flash these images on another phone. Do not flash [ginkgo](https://github.com/Huabin1010/ginkgo-mainline-linux) `dtbo` / `vbmeta` or [gemini](https://github.com/Huabin1010/gemini-mainline-linux) images here.

You need an **unlocked bootloader**. Flashing **userdata** erases Android and everything on that partition.

Vince uses **LK**, not ABL. The device tree is inside `boot.img`. There is **no** `dtbo-empty.img` step. The boot partition is **16 MiB** (`16777216` bytes); a larger `boot.img` will not flash.

## USB 2.0 only (Snapdragon 625)

Vince is **MSM8953 / Snapdragon 625**. Host **USB 3.x** (blue SuperSpeed ports, USB 3 hubs, Type-C docks that negotiate SS) has a **severe compatibility problem** with this LK:

- Downloads stall after the last OUT URB (no `DATA`/`OKAY` ACK), often around tens of MiB.
- Official `fastboot` on an AMD USB 3.0 xHCI host hangs in `usbfs`.
- `scripts/fb-usb.py` is only a workaround for that host; it is not a substitute for a working cable/port.

**Always use USB 2.0** for fastboot and ACM: a black USB 2.0 port, a USB 2.0 hub, or a cable/port that stays at High Speed (480 Mbit/s). Do not use the phone through a USB 3.0/3.1/3.2 port.

Verified: on a USB 2.0 Windows host, stock `fastboot` flashed a 2.0 GiB sparse userdata in five ~510 MiB pieces (`Sending sparse 'userdata' 1/5` … `5/5`) in ~314 s, all `OKAY`.

## Host tools

This LK enumerates as Xiaomi Hub **`18d1:d00d`**. On USB 2.0, stock Google `fastboot` (platform-tools **r28** is the one that talks to this LK) is enough:

```bash
fastboot devices
fastboot getvar product            # must be vince
fastboot flash boot out/boot.img
fastboot flash userdata out/rootfs.img   # first install; wipes userdata
fastboot reboot
```

`fastboot` splits sparse images at `max-download-size` (~510 MiB on this LK). You do not split by hand.

On a Linux **USB 3.0 AMD xHCI** host that hangs, either move the cable to USB 2.0 or use the helper in this tree:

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

Then, with the phone in LK **on USB 2.0**:

```bash
# 1. Ubuntu → userdata  (ERASES this partition)
fastboot flash userdata out/rootfs.img

# 2. Mainline kernel + HUD
fastboot flash boot out/boot.img

fastboot reboot
```

## Kernel-only update (keep Ubuntu)

The phone already runs this rootfs; you only want a new kernel or HUD:

```bash
fastboot flash boot out/boot.img
fastboot reboot
```

Do **not** flash userdata again unless you intend to wipe. Do **not** flash `recovery`, `dtbo`, `vbmeta`, or `aboot`.

`reboot bootloader` from Ubuntu often fails to re-enumerate `d00d`. Prefer power off + **Volume Down**.

## After boot

USB serial: host `/dev/ttyACM0`, gadget `0525:a4a7`. SSH is on Wi-Fi after you join a network from the HUD. The root password is **not** in this repo.

Factory Wi-Fi MAC lives in persist `wlan_mac.bin`. Do not copy that blob into git. The overlay stages a local `/lib/firmware/wlan/mac.bin` at boot.

## Restore a previous kernel

You need the `boot.img` you saved **before** flashing Linux. Example from this tree (file is gitignored):

```bash
fastboot flash boot backup/vince/boot.img
fastboot reboot
```

## Do not

- Flash these images on a non-vince device
- Flash ginkgo `dtbo` / `vbmeta` onto vince
- Put passwords or persist MAC dumps in git
- Re-flash userdata just to update the HUD
- Exceed the 16 MiB boot partition
- Fastboot or ACM over **USB 3.x** (use USB 2.0 only)
