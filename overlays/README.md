# Device tree overlays

**Language:** English | [简体中文](README.zh-CN.md)

Copied into `linux/` by `scripts/apply-overlays.sh`:

- `msm8953-xiaomi-vince-local.dtsi` — USB peripheral; disable mpss/camss/sound/gpu; WCNSS okay (module); bind this unit's TD4310 EBBG panel (`xiaomi,td4310-ebbg-fhdplus-e7`)

Upstream `msm8953-xiaomi-vince.dts` stays as in msm8953-mainline; this file is `#include`d at the end.
