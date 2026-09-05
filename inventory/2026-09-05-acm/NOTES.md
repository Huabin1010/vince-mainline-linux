# ACM boot capture 2026-09-05 23:46

Device: Vince, USB gadget `0525:a4a7` `/dev/ttyACM0`.
Flashed `out/boot.img` (`Writing 'boot'` OKAY) then reboot.
Kernel: `7.0.9-g5be94b504b80-dirty` `#7 SMP PREEMPT Sat Sep 5 23:15:05 CST 2026`.

## Files

- `boot-234616.log` — 4698 bytes captured over 75s
- `late.log` — empty (console TX already dead)

## What ACM actually delivered

Early `console=ttyGS0` CON_PRINTBUFFER (0.000s):

- Machine: Xiaomi Redmi 5 Plus
- `cont-splash@90001000` 6834 KiB still reserved (LK splash RAM)
- `psci: failed to set PC mode: -1` (always present)
- Kernel image misaligned (always present)
- CMA 32 MiB

Then USB ACM **dropped 15523 bytes**. That hole is where DRM/msm/`vince-load-drm` / HUD lines would be.

Next line is 52.6s: `random: crng init done`. Kernel still running. After that ACM is silent (gadget console TX stall; known on this host).

## Not in this dump (lost in the hole or never printed)

- `vince-load-drm:`
- `vince-init:`
- `msm` / `drm` / `td4310` / `simplefb`
- `vince-status` / `vince-diag`
- `ibb: disabling`

Cannot confirm from ACM whether msm bound or HUD started.
