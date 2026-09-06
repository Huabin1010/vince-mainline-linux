**Language:** English | [简体中文](zh-CN/wcn36xx-rx-kernel-fix-plan.md)

# WCN3660B ~6 Mbps with the panel on: kernel fix plan

Recorded 2026-09-06 evening. Same machine/firmware as [wcn36xx-rx-mcs0-hud.md](wcn36xx-rx-mcs0-hud.md). Chinese original is the full write-up; this is the English counterpart.

Target with the HUD desktop up: 5 GHz `iperf3 -P 4 -R` **≥ 80 Mbps**, RX PHY MCS 6–7, no MCS 0 lock. Headless/off must stay ~100 Mbps.

---

## What tonight’s A/B actually showed

Section 5.3 in the earlier note blamed full-screen HUD blit. That does **not** hold.

Same AP (`CMCC-9ff4-5G` @ 5180), `iperf3 -t 8 -P 4 -R`:

| Setup | Download | Retr | RX PHY after | RX IRQ / 8 s |
|-------|----------|------|--------------|--------------|
| Panel **off** | **99.7 Mbps** | 1037 | MCS 7 / 150 | ~44k, CPU0 only |
| Panel **on**, HUD drawing | **6.42 Mbps** | 459 | MCS 5 / 40 | ~55k, CPU0 |
| Panel on, HUD `SIGSTOP` (static scanout) | **6.29 Mbps** | 437 | MCS 7 after | — |
| Same assoc, HUD running again | **6.29 Mbps** | 429 | MCS 6 | — |
| Panel on, IRQ affinity **CPU7** | **1.70 Mbps** | 14 | still MCS 7 | ~96 on CPU7 |

Also: `irq/82-wcn36xx_rx` is already **FIFO 50**; HUD is nice 10. `config bss` is `nw_type=3 ht=1`. `rx_dropped` and softnet drops stay 0. ICC: display ALWAYS-votes **6400 MB/s** on `mas_snoc_bimc_0`; `slv_wcss` is **0/0**. msm8953 has **no WCSS DMA master**. `vince-wifi-tune.service` is disabled (GRO still on) — not the 6 Mbps cause.

Correct 5.3: **MDSS video-mode scanout of the 1080×2160 WC fb is enough**. Freezing the HUD does not change the number. Pronto DXE has no interconnect vote; MDP hogs BIMC/SNOC. `iw` often still shows MCS 5–7, so firmware 802.11 ACK/RA is mostly fine; MSDUs are late/dropped **in the DXE ring**, invisible to Linux stats.

Do **not** productize `smp_affinity`. ONESHOT + level-high collapsed RX when moved to CPU7.

---

## Patch order

**Sprint 1** (one `boot.img`):

- **0009** `wcn36xx`: NAPI RX, drop `IRQF_ONESHOT`, `ieee80211_rx_napi`, debugfs counters (`alloc_fail` / `reused` / ring depth). Do not hold `ch->lock` across `ieee80211_rx_*`.
- **0011** `mdp5_setup_interconnect()`: stop hardcoding 6400 MB/s; vote ~res×bpp×fps×1.5 (~800–1200 on Vince). Module param `icc_mbps` so `6400` vs `800` can be A/B’d.

**Sprint 2** if on-panel is still &lt; 40 Mbps:

- **0010** Add a real `MAS_WCSS` to `msm8953` ICC from **CAF/Lineage bus tables** (do not invent RPM ids). DT `interconnects` on `&wcnss_wifi`. `wcn36xx` votes ~150/400 MB/s while associated. Fallback: extra CPU→EBI vote only raises BIMC clock, not DXE QoS.

**Sprint 3**: cached fbdev shadow (0012); MCS0 DELBA/reassoc watchdog (0013); enable `vince-wifi-tune.service` (`chmod 755`).

Accept: off ≥ 90 Mbps; panel on ≥ 80 Mbps; `icc_mbps=6400` should put panel-on back near 6 Mbps (negative control). Always confirm `dmesg` `screen on|off`.

---

## Files

`linux/drivers/net/wireless/ath/wcn36xx/{dxe.c,txrx.c,main.c,debug.c}`  
`linux/drivers/gpu/drm/msm/disp/mdp5/mdp5_kms.c`  
`linux/drivers/interconnect/qcom/msm8953.c`  
`overlays/linux/arch/arm64/boot/dts/qcom/msm8953-xiaomi-vince-local.dtsi`

Export as `patches/linux/0009-wcn36xx-rx-napi.patch` and `0011-mdp5-icc-bw.patch`. Hot-load of `wcn36xx.ko` is not an acceptance test.
