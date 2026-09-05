# Vince live dump (LineageOS 18, 2026-09-04)

Source: wireless ADB (`adb-tls-connect`), `adb root` → uid 0.  
ROM: `lineage_vince-userdebug 11` `18.0-20201020-UNOFFICIAL-vince`.  
Kernel: `4.9.309-kuan-jsbsbxjxh66-compile` (all drivers built-in, `lsmod` empty).

Raw blobs (`boot.img`, `dmesg`, DTB) live under `hw-dump/` and are gitignored.  
Firmware blobs: `firmware/vince/` (also gitignored).

## This unit

| Item | Value |
|------|--------|
| product | vince / Redmi 5 Plus |
| SoC DT | `qcom,msm8953-qrd-sku3` / model `E7 QRD SKU3` |
| `qcom,board-id` | `<0x1000b 0x08>` |
| bootloader | `MSM8953_DAISY1.0_20191118220928` |
| verifiedboot | orange (unlocked) |
| eMMC | `7824900.sdhci` / userdata `mmcblk0p50` |
| **panel (cmdline)** | **`qcom,mdss_dsi_td4310_ebbg_fhdplus_video_e7`** |
| framebuffer | 1080×2160@60 (`mdssfb_80000`) |
| **touch (live)** | **Synaptics Lansi `3-0070`** (`lansi_dsx_v21`) |
| other TS in DT | Synaptics `3-0020` (probe fail), Novatek `3-0062` |
| battery | `Vince_sunwoda_40Kohm_4000mah` |
| Wi-Fi | `wlan0` up, WCNSS built-in |
| audio | `msm8953-snd-card-mtp` + TI TAS2557 @ I2C `2-004c` |
| LED | AW2013 @ `2-0045`, AW2023 @ `2-0046` |
| NFC | `nq-nci` @ I2C `5-0028` |
| FP | Goodix SPI `spi6.0` |

lk2nd panel token for **this phone**: `xiaomi,td4310-ebbg` / cmdline name above.  
Do not guess among the five E7 panels.

## Panel timings (active: TD4310 EBBG)

From vendor DT node `qcom,mdss_dsi_td4310_ebbg_fhdplus_video_e7`:

| | |
|--|--|
| size | 1080×2160 (0x438 × 0x870), 60 Hz, 24 bpp, 4 DSI lanes, burst |
| H | fp=130 (0x82), bp=26 (0x1a), pw=2 |
| V | bp=54 (0x36), fp=4, pw=10 |
| BL | WLED, min 1, max 0xfff |
| reset seq | 1/5ms, 0/5ms, 1/30ms |
| phy-v2 | `<0x191f090a 0x60304a0 …>` (differs from non-EBBG TD4310) |
| physical | 69×122 mm |

DSI GPIOs (TLMM, phandle 0x8c):

- TE = gpio **24** (0x18)
- RESET = gpio **61** (0x3d)

Full DCS init blobs: `live-kernel.dts` around the EBBG node. Slim (no blobs): `excerpts/panels-slim.dtsi`.

Vendor DT also contains the other four E7 panels (td4310, td4310-g55, nt36672 tianma, nt36672 csot).

## Touch vs mainline DTS

Mainline `msm8953-xiaomi-vince.dts` only describes **Synaptics RMI4 @ 0x20**.  
On this unit that address NACK; the working controller is **`synaptics_lansi,dsx-i2c` @ 0x70**. IRQ gpio **65**, reset gpio **64** (same pins as 0x20 / Novatek).

If mainline touch does not probe, first try 0x70 / Lansi, not Novatek.

## Stock boot.img (for restore)

ANDROID! v0, pagesize **2048**:

- kernel 12963752 @ `0x80008000`
- ramdisk 824000 @ `0x81000000` (stock uses +16 MiB; our 7.0 Image must **not**)
- tags `0x80000100`

Copy: `backup/vince/boot.img` and `backup/vince/recovery.img` (TWRP).

userdata (`mmcblk0p50`) is **f2fs**, ~53 GiB, currently ~26 GiB used. Android `encryptable=footer`. Putting Ubuntu on userdata will wipe this Lineage install.

## Firmware pulled

| Path | Use |
|------|-----|
| `firmware/vince/wcnss/wcnss.mdt` + `wcnss.b*` | WCN3660B PIL |
| `firmware/vince/wlan/prima/` + persist NV | prima cfg |
| `firmware/vince/gpu/a506_zap.*` `a530_*.fw` | Adreno 506 |
| `firmware/vince/touch/` | Novatek / Goodix FW (this unit uses Lansi) |

## Files

- `live-kernel.dts` — decompiled `/sys/firmware/fdt` (phandles, not labels)
- `cmdline.txt` `partitions.txt` `by-name.txt` `getprop.txt` `fstab.qcom.txt`
- `dt-compatibles.txt` — unique `compatible` strings
- `excerpts/` — panel / DSI ctrl / I2C-3 touch
- `hw-dump/` — boot.img, recovery.img, live.dtb, dmesg (gitignored)

## Gaps (review 2026-09-04)

Already enough for P0/P1/P2 (USB serial + eMMC). Remaining:

**Should dump later (need fastboot / TWRP USB):**

- `fastboot getvar all` (TWRP ADB shell hung on USB; wireless is Android only)
- `aboot` if we flash lk2nd (1 MiB). Not needed for `fastboot boot`.

**Should have for P3 display / P4 touch, not blocking first boot:**

- Vendor DTS **source** (Lineage `arch/arm64/boot/dts` for vince). Live dump is phandles only; labels need the Git tree.
- `debugfs` pinctrl dump (`mdss_default` / `mdss_sleep` pin list). `/sys/kernel/debug/pinctrl` was empty on this 4.9.
- Lansi touch firmware: none on `/vendor/firmware` (only `novatek_ts_fw.bin` / `goodix_firmware.bin`). Controller may be ROM-coded.
- Sensors: no IIO devices. Mainline bitbangs LSM6DSL on gpio 14/15; not verified on this unit.
- Camera / NFC / FP / TAS2557 cal: later stages. Chromatix libs show IMX486 + OV5675 + OV12A10.

**Not missing, just do not confuse:**

- lk2nd compatible for this panel is `xiaomi,td4310-ebbg-fhdplus-e7` (see `reference/linux-panel-drivers/config/xiaomi-vince.sh`).
- Do not copy persist `wlan_mac.bin` into git.
