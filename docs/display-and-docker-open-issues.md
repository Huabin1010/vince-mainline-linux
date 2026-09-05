**Language:** English | [简体中文](zh-CN/display-and-docker-open-issues.md)

# Vince display / Docker: open issues (2026-09-05)

Device: Xiaomi Redmi 5 Plus (`vince`, MSM8953).  
Kernel: `7.0.9-g5be94b504b80-dirty` `#5 SMP PREEMPT Sat Sep 5 12:18:23 CST 2026` (Image after the NAT rebuild).  
Rootfs: Ubuntu 26.04 arm64 on **userdata**. Day-to-day updates flash **boot** only (16 MiB cap).  
LK fastboot: USB `18d1:d00d` on the Xiaomi hub via `scripts/fb-usb.py`.  
Console: CDC ACM `0525:a4a7` (`/dev/ttyACM0`).

This page records **facts, experiments, and labelled guesses**. At the time of writing the panel is still **solid steel-blue**; the HUD and a usable kernel log have not come back stably.

The Chinese original is the full write-up. This English page is the same map.

---

## Current visible state

| Item | State |
|------|--------|
| LK / flash boot only | Works |
| Kernel + eMMC | Works (`mmc0` 58.2 GiB in ACM log) |
| USB ACM enumerates | Works |
| ACM root shell / getty executing commands | **No** on ACM0 (kernel console, echo only). Next boot: ACM1 = `vince-acm-sh` |
| Wi-Fi SSH | **No** |
| Panel | **Persistent steel blue**, backlight on |
| Tux + fbcon kmsg | Seen, then covered by steel blue / leftover splash |
| HUD (`vince-status`) | **Not stable** |
| Docker Engine | Packages on userdata; NAT built; **not re-verified** after the display mess |

Steel blue is `0xFF3D6EA8` from the old `vince-fb-fill` helper. The HUD background is `px(11,14,20)` (near black), not that colour.

---

## How we got here

Before Docker, mainline 7.0 + Ubuntu already had **panel / CPU HUD / Wi-Fi**.

Docker work then:

1. Enabled `NF_NAT` / nft / iptables-legacy and **rebuilt vmlinux** (`icmp_ndo_send` must be in vmlinux).
2. Copied **only netfilter modules** onto live userdata — **not** a matching `msm.ko` tree.
3. Installed Docker CE 29.8.0 from Tuna. On the **old** kernel `modprobe nf_nat` D-stated; dockerd hung.
4. Put `nf_nat` in `systemd-modules-load` → next boot stuck in sysinit → **no HUD, no getty**, backlight only.
5. Rescue patches (simplefb, blacklist msm, splash fill/clear, HUD 24bpp) stacked without a working on-device shell.

Display regression lines up with the NAT rebuild: **new vmlinux + incomplete userdata modules + boot-path churn**. Not the Docker debs painting the panel.

---

## Display pipeline

### LK splash RAM

```text
OF: reserved mem: ... (6834 KiB) nomap non-reusable cont-splash@90001000
```

1080×2160×3 RGB888, `no-map`. Pixels **survive reboot** until something does a full-frame `write()`.

Vince later gained a tissot-style `simple-framebuffer` on that address so `/dev/fb0` exists **without** `msm.ko`.

### What the screen did (evidence vs guess)

| What we saw | Meaning |
|-------------|---------|
| Black + backlight | Scanout/WLED up, nobody writing fb, or KMS black buffer |
| Black, **no** backlight | `[ 44.004405] ibb: disabling` and/or HUD `set_screen(0)` (`bl_power=4`) |
| Steel blue | `vince-fb-fill` full-frame `write()` from offset 0 — **proven** on this simplefb |
| Tux + kmsg | fbcon on simplefb |
| Tux then steel blue | **Guess:** splash RAM still holds the old fill; logo draws on top; when the logo goes, blue returns |
| Blue → MI logo → blue → black | Loading matching `msm.ko` (splash handoff + WLED 0) |
| Stuck blue **now** | Leftover splash not cleared **and** HUD never covered it with a full-frame write |

### simplefb `write()` vs HUD tiles

Full-frame `write()` from 0 works (steel blue visible).  
HUD used **32-row + `lseek`** updates; this simplefb **does not dirty**. Last full-frame colour (blue) stays.

HUD was later changed to a 24bpp full-frame write. The user still reports stuck blue → HUD `present()` likely never ran, or splash clear failed. **No `pidof vince-status` on device.**

### `msm.ko` trap

After the NAT rebuild, userdata `msm.ko` may not match `#5` vmlinux. A matching DRM stack was stuffed into the boot overlay.

Loading it: tears down simplefb, MI logo / black KMS, WLED probe writes 0.

`blacklist msm` keeps LK simplefb only (r8g8b8). No MDP, no GPU. `finit_module` in `vince-load-drm` **bypasses** the blacklist; `init.c` no longer calls it.

### LAB / IBB

Panel `vsp`/`vsn` are `&lab`/`&ibb`. With msm blacklisted, nothing holds them. Unused-regulator disables IBB ~40 s (`ibb: disabling`) → black picture, WLED can stay on.

local dtsi now has `regulator-always-on` on both. Only real if that DTB was in a boot.img that printed `Writing 'boot'` **OKAY**.

---

## Debug path

- ACM enumerates. **ACM0 is the gadget kernel console**: host echo, no commands. Reproduced 2026-09-05 (`id` / `uname` bounced). `U_SERIAL_CONSOLE` registers console on **port 0 only**.
- Next `boot.img` (not flashed yet): `g_serial.n_ports=2`. ACM0 = logs. ACM1 = `vince-acm-sh` (`setsid` + bash on `ttyGS1`). Banner: `VINCE ACM SHELL`.
- Host: `python3 scripts/acm-console.py` (ACM0 log) and `python3 scripts/acm-console.py shell` (ACM1).
- HUD unit now `WantedBy=sysinit.target` so it does not wait for multi-user.
- Early kmsg tags: `vince-init:`, `vince-fb-fill:` (×3), `vince-acm-sh:`, `vince-diag:`.
- No Wi-Fi SSH while the panel is wedged.

Do not stack HUD/simplefb/msm-blacklist tweaks until ACM1 can `pidof vince-status` and dump fb0 sysfs.

---

## Docker (kernel)

Packages installed (Tuna `docker-ce`, resolute). `daemon.json`: overlay2 + DaoCloud mirror.

**Do not** `modules-load` `nf_nat` at sysinit. Let dockerd load NAT.

`docker run hello-world` was **not** re-checked after the display breakage.

Flash only counts if `fb-usb.py` prints `Writing 'boot'` then `OKAY`. Xiaomi hub `18d1:d00d` only. Do not flash recovery/dtbo/vbmeta/aboot.
