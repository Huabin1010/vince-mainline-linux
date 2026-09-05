# 固件

**语言：** [English](README.md) | 简体中文

从本机抽出后放这里。blob 不入库。

| 文件 | 用途 | 主线路径 |
|------|------|----------|
| `wcnss.mdt` + `wcnss.b*` | WCN3660B Wi-Fi | `/lib/firmware/qcom/` |
| `a506_zap.mdt` + `.b00/.b01/.b02` | Adreno 506 zap | `/lib/firmware/qcom/msm8953/xiaomi/vince/` |
| `a530_pm4.fw` / `a530_pfp.fw` | Adreno 微码 | `/lib/firmware/qcom/` |

提取（需要 root / TWRP）：

```bash
adb pull /vendor/firmware_mnt/image/wcnss.mdt firmware/vince/
adb pull /vendor/firmware/a506_zap.mdt firmware/vince/
```

第一刀不依赖 GPU zap。Wi-Fi 需要 `/lib/firmware/wcnss.mdt`（链到 `qcom/`）。
