**语言：** [English](../bringup-plan-linux-7.0.md) | 简体中文

# Linux 7.0 适配计划（vince）

基线：空仓库 + 已解锁的红米 5 Plus。  
目标内核：[msm8953-mainline](https://github.com/msm8953-mainline/linux) **v7.0.9-r0**（Linux 7.0 + Vince DTS / 生成面板）。  
策略：**只换 boot**，rootfs 放 userdata。TWRP 留着当救援。

## 原则

1. 不先 `flash` 覆盖唯一能用的 Android/TWRP boot。先 `fastboot boot` 或备份再 `dd`。
2. 7.0 第一刀必须保住：eMMC 能看见 userdata、USB gadget 串口、能看到 dmesg。
3. 显示/触控/Wi-Fi 分阶段。五块屏靠 lk2nd，不要臆测本机是哪块。
4. 从 msm8953-mainline 只挑这台机需要、且第一刀用得到的补丁。

## 阶段

### P0 盘点

- [x] 对照主线 DTS / msm8953-mainline / postmarketOS / lk2nd
- [x] 仓库脚本 + `config/vince.fragment`
- [ ] TWRP 下记录分区、cmdline（尤其 `mdss_mdp.panel=`）、固件
- [ ] 备份 boot

### P1 编译 7.0

```bash
./scripts/setup-deps.sh
./scripts/setup-kernel.sh
./scripts/build-kernel.sh
./scripts/build-bootimg.sh
```

检查：`kernel@0x80008000`，pagesize 2048，39-bit VA，`USB_G_SERIAL=y`。

### P2 第一次启动

`fastboot boot out/boot.img`。成功：ACM `0525:a4a7`，initramfs 说话。有 Ubuntu 再 `switch_root`。

### P3–P7

显示（lk2nd 选屏）→ 触控 → WCN3660B → Adreno 506 → Ubuntu 桌面。

## 不在第一刀里的东西

- 不重做 rootfs（可后补，抄 ginkgo 的 debootstrap）
- 不刷 aboot / lk2nd（第一刀直接 ram-boot 主线 boot.img）
- 不把 modem 固件提交进 git
