# vince 移植参考资料

**语言：** [English](README.md) | 简体中文

社区树用 `scripts/fetch-references.sh` 拉到本目录。体积大，**不入库**。

| 路径 | 来源 | 用途 |
|------|------|------|
| `../linux/` | msm8953-mainline **v7.0.9-r0** | 第一版 7.0 内核 |
| `lk2nd/` | msm8953-mainline/lk2nd | 二次 bootloader，选屏/选触控 |
| `linux-panel-drivers/` | msm8953-mainline/linux-panel-drivers | 五块屏生成配置 |
| `pmaports/` | postmarketOS device-xiaomi-vince | deviceinfo、pagesize、依赖 |
| `mainline/` | 从内核树摘的 DTS | 对照用小文件 |

Vince 五块屏（`config/xiaomi-vince.sh`）：

- `xiaomi,td4310-fhdplus-e7`
- `xiaomi,td4310-fhdplus-e7-g55`
- `xiaomi,td4310-ebbg-fhdplus-e7`
- `xiaomi,nt36672-tianma-fhdplus-e7`
- `xiaomi,nt36672-csot-fhdplus-e7`

boot 参数来自 pmaports `deviceinfo`：`--base 0x80000000`，pagesize **2048**，`append_dtb=true`。ramdisk 按 gemini 经验改到 +64 MiB。
