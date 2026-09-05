# vince-mainline-linux

**Language:** English | [简体中文](README.zh-CN.md)

Mainline Linux bring-up for **Xiaomi Redmi 5 Plus** (codename **vince**, Qualcomm **MSM8953 / Snapdragon 625**).

This tree builds Linux 7.0 ([msm8953-mainline](https://github.com/msm8953-mainline/linux) tag `v7.0.9-r0`) plus an Ubuntu 26.04 arm64 rootfs and flashes them onto the phone. It is **not** AOSP. Ubuntu lives on **userdata**. Day-to-day kernel updates are **boot only**.

Vince uses **LK** (like gemini, not ginkgo ABL). The DTB is packed inside `boot.img`. There is **no** empty-dtbo / vbmeta step. Storage is **eMMC**. `pagesize=2048`, `--base 0x80000000`. The boot partition is **16 MiB**. Multi-panel selection needs **lk2nd**.

On the tester unit: CPU HUD (Wi-Fi, backlight, CPU/RAM), USB ACM console, WCN3660B Wi-Fi via `wcn36xx`.

| Stage | Goal | Status |
|-------|------|--------|
| P0 | Device inventory + upstream research | Done |
| P1 | Linux 7.0 + `boot.img` | Done |
| P2 | eMMC rootfs + USB serial | Done (`g_serial` ACM `0525:a4a7`) |
| P3 | DRM / TD4310 EBBG display | Done (1080×2160; HUD owns the panel) |
| P4 | Touch (Synaptics Lansi @ 0x70) | DTS present; HUD tap not verified |
| P5 | Wi-Fi (WCN3660B / `wcn36xx`) | HUD scan + NetworkManager |
| P6 | GPU Adreno 506 | Firmware extracted; GPU node still disabled |
| P7 | GNOME | Not started |
| P8 | Docker Engine | Packages on the phone; NAT kernel waiting on a boot flash |

**Flash:** [English](docs/flash-guide.md) · [中文](docs/zh-CN/flash-guide.md)

Hardware notes and the bring-up story live under [`docs/`](docs/README.md). Chinese originals are in [`docs/zh-CN/`](docs/zh-CN/README.md).

## This is not gemini / ginkgo

Sibling trees:

- [gemini-mainline-linux](https://github.com/Huabin1010/gemini-mainline-linux) — Xiaomi Mi 5 (MSM8996, LK, UFS)
- [ginkgo-mainline-linux](https://github.com/Huabin1010/ginkgo-mainline-linux) — Redmi Note 8 (SM6125, ABL, eMMC + vbmeta)

Do **not** flash ginkgo `dtbo` / `vbmeta` onto vince. Do **not** flash gemini images here.

## Quick start

```bash
# 1. Host packages (once, needs sudo)
./scripts/setup-deps.sh

# 2. Fetch kernel sources (once)
./scripts/setup-kernel.sh

# 3. Optional community trees (lk2nd, panel configs, pmaports)
./scripts/fetch-references.sh

# 4. Build kernel + vince DTB
./scripts/build-kernel.sh

# 5. Pack boot.img (must stay under 16 MiB)
./scripts/build-bootimg.sh

# 6. Flash (device in LK fastboot, USB 18d1:d00d on the Xiaomi hub)
python3 scripts/fb-usb.py flash boot out/boot.img
python3 scripts/fb-usb.py reboot
```

First install only — this wipes userdata:

```bash
./scripts/build-rootfs.sh
./scripts/configure-rootfs.sh
./scripts/build-rootfs-image.sh
python3 scripts/fb-usb.py flash userdata out/rootfs.ext4
```

Kernel sources (`linux/`) and build outputs (`out/`) are not in git. Large clones under `reference/` are gitignored; re-fetch with `scripts/fetch-references.sh`.

## Flash order

**First install** (wipes userdata):

```bash
python3 scripts/fb-usb.py getvar product    # must be vince
python3 scripts/fb-usb.py flash userdata out/rootfs.ext4
python3 scripts/fb-usb.py flash boot out/boot.img
python3 scripts/fb-usb.py reboot
```

**Kernel-only update** (keep Ubuntu):

```bash
python3 scripts/fb-usb.py flash boot out/boot.img
python3 scripts/fb-usb.py reboot
```

Do **not** flash userdata again unless you intend to wipe.

Stock `fastboot` on the Google USB ID often misses this LK. Use `scripts/fb-usb.py`, which talks to Xiaomi Hub `18d1:d00d`. Enter LK: power off, then **Volume Down + Power**. A CDC ACM gadget (`0525:a4a7`) is Ubuntu, **not** LK.

Login: USB ACM (`0525:a4a7`) or SSH over Wi-Fi. The root password is **not** in this repo. Put it in the gitignored file `rootfs-overlay/etc/vince-root-password` (see the `.example` file), or export `VINCE_ROOT_PASSWORD`.

## Layout

```
config/           Kernel config fragment
scripts/          Build, flash, and USB helpers (fb-usb.py)
docs/             English technical notes
docs/zh-CN/       Chinese originals
firmware/vince/   Device-extracted firmware (blobs gitignored)
overlays/         Local DTS included at build time
rootfs-overlay/   Files copied into the Ubuntu image and initramfs overlay
initramfs/        Static /init + CPU HUD
inventory/        Partition notes (images gitignored)
backup/vince/     Pre-flash dumps (images gitignored)
reference/        Community clones (gitignored) + mainline DTS excerpts
host/             Host USB notes (ACM gadget; not RNDIS)
```

## Documentation

| Topic | English | 中文 |
|-------|---------|------|
| Flash | [flash guide](docs/flash-guide.md) | [刷机教程](docs/zh-CN/flash-guide.md) |
| Doc index | [docs/README.md](docs/README.md) | [docs/zh-CN/README.md](docs/zh-CN/README.md) |
| First 7.0 boot | [bring-up log](docs/linux-7.0-bringup.md) | [中文](docs/zh-CN/linux-7.0-bringup.md) |
| Staged plan | [bring-up plan](docs/bringup-plan-linux-7.0.md) | [中文](docs/zh-CN/bringup-plan-linux-7.0.md) |

## Environment

See `scripts/env.sh`:

| Variable | Default | Meaning |
|----------|---------|---------|
| `KERNEL_TAG` | `v7.0.9-r0` | msm8953-mainline kernel tag |
| `KBUILD_OUTPUT` | `out/kernel` | Build tree |
| `VINCE_ROOT_PASSWORD` | *(unset)* | Root password for the image; otherwise read from the overlay file |

## License

Build scripts and original documentation in this repository are [GPL-2.0-only](LICENSE), same as the Linux kernel. Device firmware blobs are proprietary; they are provided only for running Linux on the device they were extracted from. Downstream excerpts under `reference/` keep their upstream licenses.
