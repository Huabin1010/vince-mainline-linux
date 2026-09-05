# Firmware

**Language:** English | [简体中文](README.zh-CN.md)

Extract blobs from this device. Binaries are gitignored.

| File | Use | Mainline path |
|------|-----|----------------|
| `wcnss.mdt` + `wcnss.b*` | WCN3660B Wi-Fi | `/lib/firmware/qcom/` |
| `a506_zap.mdt` | Adreno 506 zap | `/lib/firmware/qcom/msm8953/xiaomi/vince/` |
| `a530_pm4.fw` / `a530_pfp.fw` | Adreno microcode | `/lib/firmware/qcom/` |

First bring-up does not require GPU zap. Wi-Fi needs `wcnss.mdt` at `/lib/firmware/` (symlink from `qcom/`).
