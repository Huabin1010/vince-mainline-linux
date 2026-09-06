**Language:** English | [简体中文](zh-CN/wcn36xx-rx-mcs0-hud.md)

# WCN3660B slow downlink, RX MCS 0, and the HUD

Recorded 2026-09-06.  
Device: Xiaomi Redmi 5 Plus (**vince**, MSM8953 / Snapdragon 625, 8× Cortex-A53).  
Wi-Fi: Pronto **WCN3660B** (iris `rf=0x366b`), in-tree `wcn36xx`, firmware `WCN v2.0 RadioPhy vIris_TSMC_4.0`, HAL API `1.5.1.2`.  
Kernel: `7.0.9-g5be94b504b80-dirty` on msm8953-mainline `v7.0.9-r0`.  
Userspace: Ubuntu 26.04; boot HUD is `initramfs/vince-status.c` (CPU blit to `/dev/fb0` by default).

This note is measurements, A/B tests, ruled-out causes, landed changes, and what is still broken. It does not treat “100 Mbps WAN” or “bad RSSI” as the explanation — those fail the controls.

The Chinese original is the primary write-up: [zh-CN/wcn36xx-rx-mcs0-hud.md](zh-CN/wcn36xx-rx-mcs0-hud.md). This page is the English counterpart with the same facts.

---

## Symptom

On the same phone and AP (`CMCC-9ff4` / `CMCC-9ff4-5G`):

- **Download (host → phone, STA RX)** often 0.2–0.8 Mbps.
- **Upload (phone → host, STA TX)** much better (~11 Mbps early, ~40–50 Mbps after other fixes).
- `iw`: `rx bitrate: 6.5 MBit/s MCS 0` while `tx bitrate` stays MCS 3–7 @ 40 MHz.
- RSSI typically **−30 to −55 dBm**.
- SSH felt frozen; ICMP RTT sometimes **1.0–1.6 s**.
- Both 2.4 GHz and 5 GHz.

`iw rx bitrate` is the **last frame’s** rate from the RX BD `rate_id`, not TCP throughput and not the association capability.

`6.5 MBit/s MCS 0` is **HT20 MCS 0** in `wcn36xx_rate_table[]`. A 5 GHz beacon is usually **6.0 Mbps OFDM (legacy)** with no `MCS` token. So this is not “idle beacon artefact”.

Download PHY rate is chosen by the **AP**. Missed ACKs / late DXE processing make the AP step down. Once it sits on MCS 0 it **does not climb back** until reassociation — restoring CPU frequency alone is not enough.

---

## What was ruled out

LAN iperf3 (not WAN). RSSI fine while TX is HT40. `power_save: off`. `UseDNS` not enabled. ~3.5 GiB RAM, `rx_dropped` often 0, `softnet` drops 0.

---

## Layered causes (all real; they stack)

1. **First `CONFIG_BSS` with `sta == NULL` tagged a 5 GHz HT BSS as 11A** (`nw_type=0 ht=0`), then two updates to 11N. Pronto RA can stay slow. After the fix, all three lines are `nw_type=3 ht=1`. See `0006` + `smd.c` wiphy-HT fallback, `0008`.

2. **HUD screen-off wrote `powersave` to all eight CPUs → 652800 kHz.** Killing HUD did **not** restore the governor. RX stayed MCS 0 until reassoc. `cpu_idle_blank()` is now a no-op; `vince-wifi-tune.sh` sets `schedutil`.

   Control: `powersave` + HUD killed → still MCS 0 / ~0.2 Mbps; `schedutil` without reassoc → still MCS 0; `schedutil` + reassoc → MCS 7 / ~100 Mbps.

3. **HUD on, full-screen fb0 blit (~70–80% CPU).** Governor can stay `schedutil` @ ~2 GHz. 5 GHz TCP download still ~**6 Mbps** while `iw` often still shows MCS 6–7 (high Retr). Screen **off** (confirmed in dmesg) → **~103 Mbps**. This is **not** the same failure as (2). Power key **toggles**; check `dmesg` for `screen off` vs `screen on`.

4. **BA window + threaded RX IRQ** (`0007`). `WCN36XX_AGGR_BUFFER_SIZE` is `u8` (256 overflows to 0). After reboot with the module, HUD-off download went ~0.3 → ~98 Mbps. `IRQF_ONESHOT` on a **level-high** RX IRQ was not A/B’d alone.

5. **IMPS on `CONF_IDLE`:** no dedicated A/B; driver no longer `enter_imps` while idle-associated.

IRQs: `wcn36xx_rx` GIC 178 Level, counts only on CPU0 despite affinity `ff`.

---

## Numbers after flashing the combined boot.img (2026-09-06)

iperf3 `-P 4` vs host `192.168.1.148`. WCN3660B is 11n 1×1 40 MHz (150 MBit/s PHY max). ~100 Mbps TCP is in the right ballpark; the AP’s 1170 Mbit/s scan figure is not.

| Setup | Download | Upload | RX PHY |
|-------|----------|--------|--------|
| HUD **killed**, 5 GHz | **100–103 Mbps** | ~43 Mbps | MCS 7 / 150 |
| **Screen off**, 5 GHz | **103 Mbps** | ~44 Mbps | MCS 7 / 150 |
| HUD **drawing**, 5 GHz | **~6 Mbps** | ~21 Mbps | often still MCS 6–7 |
| HUD on, 2.4 GHz | 93 Mbps once; ~6 Mbps another time | ~50 Mbps | unstable |

Ping with `schedutil`: **2–5 ms**. With `powersave`/MCS 0: **~1 s**.

---

## Accurate status

- **Off as a headless box:** download ~100 Mbps, MCS 7, governor not pinned at 652 MHz, first BSS is 11N.
- **Panel on (even with HUD `SIGSTOP`):** 5 GHz download still ~6 Mbps. Not the blit; MDSS scanout + 6.4 GB/s MDP ICC vote vs no WCSS master. See [wcn36xx-rx-kernel-fix-plan.md](wcn36xx-rx-kernel-fix-plan.md).

Do not say “Wi-Fi is fixed” for every scene.

---

## Repro / check

```bash
dmesg | grep -E 'screen off|screen on' | tail -1
dmesg | grep 'config bss'          # want nw_type=3 ht=1 only
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
iw dev wlan0 link
iperf3 -c <host> -t 20 -P 4 -R
```

If RX is stuck at `6.5 MBit/s MCS 0`, check governor, then reassociate. Killing the HUD is not enough.

`M=` module builds land in `linux/drivers/.../wcn36xx.ko`, not always `out/modules/`. Confirm with `md5sum` and `config bss` logs.

Patches: `patches/linux/0006-wcn36xx-5ghz-ht-rates.patch`, `0007-wcn36xx-rx-throughput.patch`, `0008-wcn36xx-ht-bss-no-imps.patch`. Kernel plan: [wcn36xx-rx-kernel-fix-plan.md](wcn36xx-rx-kernel-fix-plan.md).
