# 设备树 overlay

**语言：** [English](README.md) | 简体中文

编译时由 `scripts/apply-overlays.sh` 拷进 `linux/`：

- `msm8953-xiaomi-vince-local.dtsi` — USB `dr_mode=peripheral`；关掉 mpss/camss/sound/gpu；WCNSS 打开（模块）；本机面板绑 `xiaomi,td4310-ebbg-fhdplus-e7`（TD4310 EBBG）

上游 `msm8953-xiaomi-vince.dts` 保持 msm8953-mainline 原版，只在文件末尾 `#include` 这份 local dtsi。
