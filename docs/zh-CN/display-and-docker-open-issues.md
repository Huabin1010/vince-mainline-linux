**语言：** [English](../display-and-docker-open-issues.md) | 简体中文

# Vince 显示 / Docker 适配：现存问题（2026-09-05）

设备：Xiaomi Redmi 5 Plus（`vince`，MSM8953）。  
内核：`7.0.9-g5be94b504b80-dirty` `#5 SMP PREEMPT Sat Sep 5 12:18:23 CST 2026`（NAT 全量重编之后的 Image）。  
根文件系统：Ubuntu 26.04 arm64，在 **userdata**。日常只刷 **boot**（16 MiB 上限）。  
LK fastboot：USB `18d1:d00d`，必须走小米 Hub + `scripts/fb-usb.py`。  
串口：CDC ACM `0525:a4a7`（`/dev/ttyACM0`）。

本文只记录**已经发生的事实、实验和未证实的推断**。写完时屏幕仍是**持续钢蓝色**，HUD 和可交互内核 log 都没有稳定恢复。

---

## 1. 当前用户可见状态

| 项目 | 状态 |
|------|------|
| 能进 LK / 只刷 boot | 可以 |
| 内核起来、eMMC 探测 | 可以（ACM 日志里有 `mmc0 … 58.2 GiB`） |
| USB ACM 枚举 | 可以（`0525:a4a7`） |
| ACM 上 root shell / getty 执行命令 | **不行**（ACM0 = kernel console，只有回显）。下一版 boot：ACM1 = `vince-acm-sh` |
| Wi-Fi SSH | **不行**（局域网扫不到 22） |
| 屏幕 | **持续钢蓝色**；背光有 |
| 企鹅 + 内核 log | 曾出现过，后来被钢蓝盖住或 splash 残留盖住 |
| HUD（`vince-status`） | **未稳定出现** |
| Docker daemon | 包已装在 userdata；NAT 内核编过；**未在新显示路径上验证** |

钢蓝色的像素值来自早期调试程序 `vince-fb-fill`：XRGB `0xFF3D6EA8` / r8g8b8 `3d,6e,c8`。HUD 主背景是 `px(11,14,20)`，几乎是黑的，**不是**这个蓝。

---

## 2. 问题是从哪一步开始的

Docker 适配之前：主线 7.0 + userdata Ubuntu，**面板 / HUD / Wi-Fi 已经能用**（CPU HUD，非 GLES）。

Docker 适配做了这些不可逆的组合：

1. 打开 `NF_NAT` / `NF_TABLES` / iptables-legacy 等，**全量重编 vmlinux**（`icmp_ndo_send` 必须进 vmlinux）。
2. `modules_install` 后只把 **netfilter 模块**拷到正在跑的 userdata，**没有把整棵匹配的 `msm.ko` 树同步上去**。
3. 用清华源装了 Docker CE 29.8.0。当时 **正在跑的旧内核** `modprobe nf_nat` 会 D 住（缺 `icmp_ndo_send`），`dockerd` 跟着卡。
4. 把 `nf_nat` 写进 `systemd-modules-load`，下一次开机 sysinit 卡住 → **HUD / getty 起不来**，只剩背光。
5. 之后为了救显示，又叠加了 simplefb、blacklist msm、清 splash、改 HUD 24bpp 等，状态更乱。

**结论：** 显示回归的时间点和 Docker 内核重编对齐。直接原因是「新 vmlinux + 旧/不完整 userdata 模块 + 开机路径乱改」，不是 Docker 用户态包本身画坏了屏幕。

---

## 3. 显示链路：硬件事实

### 3.1 LK continuous splash

内核启动日志（ACM 抓到的）里有：

```text
OF: reserved mem: 0x0000000090001000..0x00000000906ad97f (6834 KiB) nomap non-reusable cont-splash@90001000
```

对应 DTS（`msm8953-xiaomi-vince.dts`）：

```dts
cont_splash_mem: cont-splash@90001000 {
    reg = <0x0 0x90001000 0x0 (1080 * 2160 * 3)>;
    no-map;
};
```

1080×2160×3 = RGB888。这块是 **LK 留给连续 splash 的物理显存**，`no-map`，重启后 RAM 里的像素会留下（除非有人整帧覆盖）。

tissot 在 `chosen` 里加了 `simple-framebuffer` 指到同一地址。Vince 原先没有。后来在 `msm8953-xiaomi-vince-local.dtsi` 里补了 simplefb + MDSS 时钟，所以**不加载 `msm.ko` 也能有 `/dev/fb0`**。

### 3.2 用户观察到的几种画面（按时间）

| 现象 | 解释（已证实 / 推断） |
|------|------------------------|
| 只有背光、全黑 | 面板偏置或 scanout 在，但没人写 fb；或 MDP 抢走 simplefb 后缓冲是黑的。WLED 仍亮。 |
| 黑屏且**没有**背光 | `ibb: disabling`（约 44 s）关掉面板负压；或 HUD `set_screen(0)` 把 `bl_power=4` / brightness=0。 |
| 钢蓝色 | `vince-fb-fill` 曾经整帧 `write()` 成功。simplefb **认从 offset 0 的整帧 write**。 |
| 企鹅 + 内核 log | `CONFIG_LOGO` + fbcon 画在 simplefb 上。 |
| 企鹅 → 钢蓝 | **推断（未在设备上 `pidof` 证实）：** splash RAM 里仍是上次的钢蓝；企鹅画在上面；logo 结束后整块蓝又露出来。和「当前 boot 是否还调用填色程序」不是同一件事。 |
| 钢蓝 → MI logo → 钢蓝 → 黑 | 加载 `msm.ko` 时 splash handoff（MI logo），再 fill，再 KMS 黑缓冲。 |
| 持续钢蓝（当前） | splash 残留没被清掉，**且 HUD 没有用同样的整帧 write 盖上去**。 |

### 3.3 已证实：simplefb 的 `write()` 行为

`vince-fb-fill` 从 offset 0 **一次写完整帧**，钢蓝能看见。  
HUD 原先按 **32 行 + `lseek`** 写，simplefb **不更新**。所以会出现「最后一次整帧是钢蓝，HUD 怎么画都还是蓝」。

后来 HUD 改成 24bpp 整帧 write，但用户仍报持续钢蓝 → **要么这段 HUD 代码没真正跑到 present，要么 splash 清零失败、HUD 也没起来。** 缺少设备上的 `pidof vince-status` 和 `journalctl -u display-unblank`。

### 3.4 `msm.ko` 进退两难

NAT 重编后 userdata 上的 `msm.ko` 可能和 `#5` vmlinux **vermagic 不一致**。匹配的 DRM 栈（`msm.ko` 960 K + `drm_kms_helper` 等，合计约 1.8 MiB，xz 约 370 K）后来打进了 boot overlay。

一加载匹配的 `msm.ko`：

- 拆掉 simplefb
- 出现 MI logo / 黑 KMS
- WLED 探路写成 0（历史 bug：DRM bind 后背光变 0）

因此加了 `etc/modprobe.d/vince-msm.conf`：

```
blacklist msm
blacklist msm_drm
```

**代价：** 永远停在 LK simplefb（r8g8b8），没有 MDP/DSI 驱动、没有 GPU。这不是桌面路径，只是「还能看见东西」。

`vince-load-drm` 用 `finit_module` **绕过 blacklist**。当前 `init.c` 已不再调用它，但二进制一度打进 initramfs。

### 3.5 面板电源：LAB / IBB

ACM 日志（有一次抓到后半段）里有：

```text
[   44.004405] ibb: disabling
```

面板 `vsp-supply = <&lab>`，`vsn-supply = <&ibb>`。这些 regulator 原本由 **已 probe 的 panel 驱动** 拉住。blacklist msm 之后没人占用，内核 unused-regulator 大约 40 s 关掉 IBB → **画面没了，WLED 还可以亮**。

local dtsi 已加：

```dts
&ibb { regulator-boot-on; regulator-always-on; };
&lab { regulator-boot-on; regulator-always-on; };
```

是否生效取决于那次带该 DTB 的 `boot.img` 是否刷成功。刷机脚本在 download 后读 OKAY 曾多次 USB 失败，**不能假定每一次「看起来像刷了」都写进了 boot 分区**。只有出现 `Writing 'boot'` + `OKAY` 才算数。

---

## 4. 控制台 / 调试：为什么没法在设备上跑脚本

### 4.1 ACM

- `g_serial` 内置，内核起来就会枚举 ACM。这点可靠。
- cmdline（旧）：`console=tty0 console=ttyGS0,115200 loglevel=8 …`  
  **0.000s 时只有 dummy tty0**：`printk: legacy console [tty0] enabled`。ttyGS0 要等 gadget bind。
- USB ACM **丢包严重**（`[missed 15k bytes]`）。simplefb / msm / HUD 日志正好在丢失区间。
- 往 **ACM0** 写命令：只有 **回显、不执行**。2026-09-05 在现网复现：`id` / `uname` 原样弹回，没有 prompt。  
  **已证实：** `CONFIG_U_SERIAL_CONSOLE=y` 让 `gserial_alloc_line()` 给 **port 0**（`ttyGS0`）`register_console`。n_tty ECHO 开着，没有 session leader → 回显、不跑命令。`serial-getty@ttyGS0` 怎么改 Type/`--autologin` 都没用。
- **下一版 boot（未刷）：** `g_serial.n_ports=2`。port 0 仍是 kernel console（主机 `/dev/ttyACM0`，只看 log）。port 1 没有 console（`!*line_num` 才 `gs_console_init`）。initramfs chroot 之后 fork `vince-acm-sh`，在 `ttyGS1` 上 `setsid` + bash（主机 `/dev/ttyACM1`）。GS0 getty 已 mask。
- 主机：`python3 scripts/acm-console.py` 看 ACM0 log；`python3 scripts/acm-console.py shell` 进 ACM1。Banner 是 `*** VINCE ACM SHELL on /dev/ttyGS1 ***`。

### 4.2 SSH

Wi-Fi 在 HUD/WCNSS 正常时才有。显示坏掉期间局域网扫 **22 端口没有 Vince**。  
厂机 MAC 应为 persist `wlan_mac.bin`（OUI `80:ad:16…`）。DTS 里有占位 `02:00:00:00:00:01`。NM 随机 MAC 也曾怀疑过，已加 `wifi.cloned-mac-address=permanent`，**未在坏显示期间验证**。

### 4.3 因此

**当前跑着的 Image 仍然没有 shell。** 下一版 boot 用 ACM1 上的 `vince-acm-sh`。在那之前，诊断文件可能写在 userdata 上但读不出来。

---

## 5. Docker / 内核

### 5.1 已完成（用户态）

- apt：清华 `ubuntu-ports` + `docker-ce`（HTTP，resolute）。
- 已装：`docker-ce` 29.8.0、cli、containerd 2.3.4、buildx、compose。
- `/etc/docker/daemon.json`：overlay2 + `docker.m.daocloud.io`（清华只镜像 CE 包，不镜像 Hub）。
- userdata 很小（约 2.3 G），装完后空闲曾到 ~100–200 M。

### 5.2 内核 NAT

`config/vince.fragment` 打开了 `NF_NAT=m`、`NF_TABLES=m`、iptables-legacy、MASQUERADE 等。  
`out/kernel/vmlinux` 里有 `icmp_ndo_send`。  
**不要**在 `systemd-modules-load` 里加载 `nf_nat`：会在 sysinit `register_pernet_subsys` 卡住（旧内核必现，新内核也怕）。应让 dockerd 自己 load。

### 5.3 未验证

- 新 Image 刷上之后 `modprobe nf_nat` 是否还 D 住。
- `docker run --rm hello-world`。
- iptables-nft vs legacy 与已编模块是否匹配。

---

## 6. 其它内核 / 性能问题（未修或只改了 fragment）

| 项 | 说明 |
|----|------|
| GPU DTS `status = "disabled"` | HUD 只能 CPU 刷 1080×2160。这是显示性能上限。 |
| `clk_ignore_unused` / `pd_ignore_unused` | 保 boot；时钟不关，发热。 |
| THP ALWAYS（arm64 defconfig） | fragment 已改 MADVISE，**需要再编一次内核才进 Image**。当前跑的仍是 ALWAYS。 |
| 无 RTC HCTOSYS | 时间停在错误日期，apt 会「Release not valid yet」。 |
| CMA 32 MiB | fbdev 勉强够；以后开 Adreno 要加大。 |
| boot 分区 16 MiB | Image.gz ≈ 15.3 MiB。initramfs 必须 xz。多 1 byte 的 download 包在这台 xHCI 上容易卡死。 |
| `fb-usb.py` | 长度整除 512 需要短包；download 后读 OKAY 曾多次 `Input/Output Error`。只有 `Writing 'boot'` + `OKAY` 才算刷进去。 |
| Kernel image misaligned | LK 加载地址，每次启动都有。 |
| `psci: failed to set PC mode: -1` | 每次都有，未单独查。 |

---

## 7. 做过、但没有把显示修稳的改动（不要再盲目叠）

按时间粗排：

1. NAT 进 fragment + 全量 `Image.gz` + modules。  
2. netfilter ko 拷到 userdata；`vince-docker.conf` 里 `nf_nat` → 黑屏有背光。  
3. 去掉 modules-load 里的 NAT；HUD 先于 Wi-Fi。  
4. 杀掉 initramfs 里占 `ttyGS0` 的 kmsg 子进程；getty `Type=simple`。仍无 shell。  
5. 把匹配的整套 `msm.ko` 打进 overlay，initramfs 里 `finit_module` → MI logo / 黑屏。  
6. `simple-framebuffer` 指向 splash；`vince-fb-fill` 钢蓝。钢蓝能看见 → **证明整帧 `write()` 有效**。  
7. blacklist `msm`。钢蓝不再变成 MI logo，但停在钢蓝。  
8. HUD 改 24bpp；tile+lseek **对 simplefb 无效**。  
9. IBB/LAB always-on，避免 44 s 灭面板。  
10. 去掉填色、HUD 整帧 write。用户仍报钢蓝。  
11. 把 fill 改成清黑，又把 overlay 做成 `exit 0` 空脚本 → **userdata 上再也没有能清 splash 的程序**，残留钢蓝一直在。  
12. 诊断 dump 到 ttyGS0/kmsg，主机没收到。

这些改动**不要再叠加**，除非有设备上的 `dmesg` / `ps` / fb0 sysfs。

---

## 8. 当前树里和显示相关的开关（现状，不是建议立刻改）

| 位置 | 现在做什么 |
|------|------------|
| `local.dtsi` `framebuffer@90001000` | simplefb r8g8b8 + MDSS clocks |
| `&ibb` / `&lab` | always-on / boot-on |
| `&gpu` | disabled |
| `vince-msm.conf` | blacklist msm |
| `vince-display.conf` | 不再 `modules-load msm` |
| `display-unblank.service` | `WantedBy=sysinit.target`（local-fs 之后就画 HUD，不再等 multi-user） |
| `display-unblank.sh` | 不 load msm；清 splash；exec `vince-status` |
| `vince-status.c` | CPU HUD，24bpp 整帧 write；空闲熄屏已关 |
| initramfs `/vince-fb-fill` | 清黑；geometry 打 3 遍 kmsg |
| `vince-acm-sh` | chroot 后占 `ttyGS1`；没有 bash 时走 builtin `cat/ls/fb` |
| cmdline | `g_serial.n_ports=2`；GS0 console + GS1 shell |

---

## 9. 下一步

1. 刷带 `g_serial.n_ports=2` + `vince-acm-sh` 的 `out/boot.img`（必须 `Writing 'boot'` + `OKAY`）。
2. 主机应出现 **两个** `ttyACM*`。ACM0 抓 log（grep `vince-init:` / `vince-fb-fill:` / `vince-acm-sh:` / `vince-diag:`）。ACM1 应看到 `VINCE ACM SHELL`，可以 `pidof vince-status`、`cat /sys/class/graphics/fb0/name`。
3. 若 dual-ACM 枚举失败（一个 ACM 都没有）：Vol+Power 回 LK，去掉 cmdline 里的 `g_serial.n_ports=2` 再刷（shell 会 fallback 到 GS0）。
4. 有了 shell 再决定：只清 splash 继续 simplefb HUD，还是同步整棵匹配的 `/lib/modules/$(uname -r)` 后受控加载 `msm`。

HUD / simplefb / msm blacklist **仍然不要盲改**；这次只动了调试路径和 HUD 的启动时机（sysinit）。

---

## 10. 刷机注意

```bash
python3 scripts/fb-usb.py getvar product    # 必须 vince
python3 scripts/fb-usb.py flash boot out/boot.img
# 必须看到：Writing 'boot' 然后 OKAY
python3 scripts/fb-usb.py reboot
# 起来之后：
python3 scripts/acm-console.py          # ACM0 内核 log
python3 scripts/acm-console.py shell    # ACM1 真正的 shell
```

USB：Bus 005、`18d1:d00d`。Download 长度不要整除 512（这台 AMD xHCI 不发 ZLP）。  
不要刷 recovery / dtbo / vbmeta / aboot。
