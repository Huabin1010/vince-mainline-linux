# 设备盘点

TWRP / 现网 Android 的 cmdline、分区、dmesg 放这里。原始 dump 不入库。

第一刀必须抄下：

- `fastboot getvar product`（必须是 `vince`）
- `/proc/cmdline` 里的 **`mdss_mdp.panel=`**
- userdata 分区号
- 已解锁（`verifiedbootstate=orange`）

2026-09-04 LineageOS 现网 dump：[`2026-09-04-lineage/NOTES.md`](2026-09-04-lineage/NOTES.md)。  
本机面板是 **`td4310_ebbg`**，触控是 **Synaptics Lansi @ 0x70**。
