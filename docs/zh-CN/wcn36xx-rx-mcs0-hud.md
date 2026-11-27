**语言：** [English](../wcn36xx-rx-mcs0-hud.md) | 简体中文

# WCN3660B 下行极慢、RX 掉到 MCS 0、与 HUD 的关系

记录日期：2026-09-06。  
机器：Xiaomi Redmi 5 Plus（代号 **vince**，MSM8953 / Snapdragon 625，八核 Cortex-A53）。  
Wi-Fi：Pronto **WCN3660B**（iris `rf=0x366b`），主线驱动 `drivers/net/wireless/ath/wcn36xx`，固件 `WCN v2.0 RadioPhy vIris_TSMC_4.0`，HAL API `1.5.1.2`。  
内核：`7.0.9-g5be94b504b80-dirty`（msm8953-mainline `v7.0.9-r0` 上的本地补丁）。  
用户空间：Ubuntu 26.04 aarch64；开机 HUD 为 `initramfs/vince-status.c`（默认 CPU 写 `/dev/fb0`，可选 GLES）。

本文只记录**实测现象、对照实验、已排除项、已落地改动、仍未解决的部分**。不把「家里宽带 100 Mbps」或「信号差」当成原因——那些在对照里站不住。

---

## 1. 现象（用户可感知的）

同一台手机、同一套 AP（`CMCC-9ff4` / `CMCC-9ff4-5G`），在 2026-09-06 的局域网测速中反复出现：

1. **下载（本机 → 手机，STA RX）极慢**，常见 0.2–0.8 Mbps，有时只有几十 KB/s。
2. **上传（手机 → 本机，STA TX）明显好于下载**，早期约 11–13 Mbps，后来在修复后可达 40–50 Mbps。
3. `iw dev wlan0 link` 经常显示：
   - `rx bitrate: 6.5 MBit/s MCS 0`（HT20 MCS0）
   - `tx bitrate:` 仍是 MCS 3–7、40 MHz（例如 `60.0 MBit/s MCS 3 40MHz short GI`）
4. 信号并不差：RSSI 大约 **-30 ～ -55 dBm**（5 GHz 常见 -35～-45 dBm，2.4 GHz 常见 -28～-35 dBm）。
5. SSH 交互「卡住」、敲一下要等很久；`ping` 有时到 **1.0–1.6 秒**，而不是局域网该有的 2–5 ms。
6. 2.4 GHz 和 5 GHz **都会**出现下行差，所以不是「5 GHz 没开 HT」这一个原因能单独解释全部时间线（5 GHz 另有一层 11A 误配，见第 5 节）。

方向要分清：

| 名称 | 流量方向 | 谁决定 PHY 速率 |
|------|----------|-----------------|
| 用户说的「下载」 | 本机 iperf3 往手机灌 | **AP 发给 STA 的速率**（AP 侧速率控制） |
| 用户说的「上传」 | 手机往本机发 | **STA 固件 RA 发给 AP 的速率** |

`iw` 的 `rx bitrate` 是驱动从 RX 描述符 `rate_id` 填进 mac80211 的**最近一帧**速率，不是协商能力，也不是 TCP 吞吐量。

---

## 2. 测试拓扑与方法

```
本机（iperf3 -s）  192.168.1.148
        ↑↓ 同一局域网 AP
vince wlan0        192.168.1.154
```

- 测速：`iperf3 -c 192.168.1.148`，下载加 `-R`，并行流 `-P 4`，时长 12–20 s。
- 链路：`iw dev wlan0 link`、`iw dev wlan0 station dump`。
- 中断：`/proc/interrupts` 中 `wcn36xx_rx`（GIC SPI 178，Level）与 `wcn36xx_tx`（177）。
- CPU：`scaling_governor`、`scaling_cur_freq`、HUD `ps -o pcpu`。
- 固件 BSS：`dmesg | grep 'config bss'`（驱动打的 `nw_type` / `ht` / `ch` / `ext`）。
- 熄屏：向 `pm8941_pwrkey`（`/dev/input/event0`）注入 `KEY_POWER`；以 `dmesg` 里 `vince-status: screen off|on` 为准，不要只看背光。

AP 能力：扫描里 5 GHz 报 1170 Mbit/s 量级，是路由器自己的 11ac 多流数字。vince 的 wcn36xx 只做到 **802.11n、1×1、40 MHz**，理论峰值约 MCS7 40 MHz SGI = **150 MBit/s PHY**。TCP 跑到 ~100 Mbps 已经接近这块芯片在 40 MHz 上的合理上限，不是「没跑满路由器标称 1170」。

---

## 3. 先排除什么

| 假设 | 为何排除 |
|------|----------|
| 家宽只有 100 Mbps 所以下载慢 | 测的是 **LAN iperf3**，不经过 WAN。修复后同拓扑下载 ~100 Mbps。 |
| 信号太差 | RSSI -30～-45 dBm；TX 同时能跑 MCS 3–7 / 40 MHz。 |
| 只是 2.4 GHz 拥堵 | 5 GHz（5180 MHz，信道 36）同样 RX MCS 0、下载 <1 Mbps。 |
| `iw` 空闲显示 MCS 0 只是 beacon | 5 GHz beacon 一般是 **6.0 Mbps OFDM（legacy）**。驱动表里 6 Mbps 是 `RX_ENC_LEGACY`。`6.5 MBit/s MCS 0` 对应表项 `{ 65, 0, RX_ENC_HT, 0, RATE_INFO_BW_20 }`，是 **HT20 MCS0**。下载过程中该行也常一直停在 MCS 0，不是「空闲看错了」。 |
| 单纯 SSH `UseDNS` | `sshd_config` 里 `UseDNS` 仍注释掉；慢的是 ICMP 和 TCP 数据面。 |
| 内存不足 | 约 3.5 GiB RAM，空闲 >2.5 GiB；`wlan0` `rx_dropped` 在对照里经常是 0。 |
| 软中断 backlog | `/proc/net/softnet_stat` 第二列（dropped）为 0。 |
| mac80211 省电（`iw get power_save`） | 实测 `Power save: off`。NM 里 `wifi.powersave=2`（关闭）。 |

没排除、且后来被实验钉住的，是：**本机来不及处理 RX / 回 ACK → AP 降速并可能锁在 MCS 0**；以及 **第一次 `CONFIG_BSS` 把 HT 热点配成 11A**。

---

## 4. `iw` 的 MCS 0 是什么意思

`wcn36xx_rx_skb()` 用 RX BD 的 `rate_id` 查 `wcn36xx_rate_table[]`。和现象直接相关的几档：

| `rate_id` 区段 | 编码 | `iw` 看起来像 |
|----------------|------|----------------|
| 11ag 6 Mbps | legacy | `6.0 MBit/s`（**没有** `MCS`） |
| 11n HT20 MCS0 | HT | **`6.5 MBit/s MCS 0`** |
| 11n HT40 MCS0 | HT 40 MHz | `13.5 MBit/s MCS 0` |
| 11n HT40 MCS7 SGI | HT 40 MHz SGI | `150.0 MBit/s MCS 7 40MHz short GI` |

因此日志里反复出现的 `rx bitrate: 6.5 MBit/s MCS 0` 应读成：**对端正在用 HT MCS0、20 MHz 给我们发**，不是「没关联上 11n」。

TX 同时显示 40 MHz MCS3+，说明 **本机发出去的 HT 能力还在**；差的是 **AP 认为我们收不好**。这是 STA 收包/ACK 质量问题，不是天线坏了只影响一边那么简单（TX 好、RX 差，更符合「来不及 ACK」而不是「射频一边死了」）。

AP 的速率控制一旦落到 MCS 0，**即使本机 CPU 已经恢复，也不会立刻升回来**。对照里：只把 governor 改回 `schedutil`、不重关联，RX 仍停在 MCS 0、iperf 下载仍 <1 Mbps；`nmcli connection up` 重关联后立刻 MCS 7、下载 ~100 Mbps。

---

## 5. 叠在一起的几层原因

时间线上不是单一 bug。下面按「证据强度」分开写。后一层会掩盖前一层的修复效果。

### 5.1 5 GHz 第一次 `CONFIG_BSS` 被标成 11A（驱动）

`dmesg` 在关联时会出现：

```text
wcn36xx: config bss … nw_type=0 ht=0 ch=36 ext=1
wcn36xx: config bss … nw_type=3 ht=1 ch=36 ext=1
wcn36xx: config bss … nw_type=3 ht=1 ch=36 ext=1
```

枚举：`nw_type=0` → `WCN36XX_HAL_11A_NW_TYPE`，`3` → `WCN36XX_HAL_11N_NW_TYPE`。

mac80211 第一次 `config_bss` 时 **`sta == NULL`**。旧逻辑是：

- 有 `sta` 且 HT → 11N  
- 否则只要是 5 GHz → **11A**

于是固件先按 11A 建 BSS。后面两次带 `sta` 的更新改成 11N，但 Pronto 的 RA 有时已经按 OFDM/低速走了。这和更早的 5 GHz「只有几十 KB/s」一致（补丁 `0006-wcn36xx-5ghz-ht-rates.patch` 已修「HT BSS 被标 11A」和 OFDM 位图移位；本次又补了 **sta 为空时也按芯片 HT 能力报 11N**）。

修完并加载正确 `.ko` 之后，关联日志变为三次都是 `nw_type=3 ht=1`，不再先来一行 `ht=0`。

### 5.2 HUD 熄屏把八核锁成 `powersave` 652.8 MHz（用户态，已修）

`vince-status` 熄屏路径原先调用 `cpu_idle_blank(1)`，对每个 CPU 写：

```text
/sys/devices/system/cpu/cpuN/cpufreq/scaling_governor  ← "powersave"
```

MSM8953 上 `powersave` 把频率钉在 **652800 kHz**。

对照（同一关联、同一 5 GHz）：

| 步骤 | governor | 频率 | `iw` RX | iperf 下载 |
|------|----------|------|---------|------------|
| HUD 亮着或刚熄屏 | `powersave` | 652800 | MCS 0 | ~0.2 Mbps |
| `kill` HUD，**不**改 governor | 仍 `powersave` | 652800 | **仍 MCS 0** | ~0.26 Mbps |
| 只写回 `schedutil`，**不重连** | `schedutil` | ~2.0 GHz | **仍 MCS 0** | ~0.13 Mbps |
| `schedutil` + **重新关联** | `schedutil` | ~2.0 GHz | MCS 7 / 150 | **~100 Mbps** |

结论：

1. 关掉 HUD **不会**自动恢复 governor（进程被杀没有 atexit 写回）。
2. CPU 已经拉满也救不回已经锁死的 AP 速率，必须重关联。
3. 652 MHz 八核 A53 + 全部 `wcn36xx_rx` 中断打在 CPU0（`/proc/interrupts` 上 IRQ 82 只有第一列在涨），来不及在 SIFS 里处理 DXE / 回 ACK，是 MCS 0 的充分条件之一。

当前源码里 `cpu_idle_blank()` 已改为空操作，熄屏只关背光/fb blank。`vince-wifi-tune.sh` 会把 governor 设回 `schedutil`。

### 5.3 HUD 亮屏整帧 blit 抢内存带宽（用户态，**未完全解决**）

关掉 `powersave` 之后，governor 可以一直是 `schedutil`、频率 ~2.0 GHz，**亮着屏画 HUD 时 5 GHz 下载仍会掉到约 6 Mbps**。

此时 `iw` 往往 **仍显示 MCS 6–7 / 40 MHz**，但 TCP 重传很多（iperf `Retr` 数百～上千）。这和 5.2 不同：5.2 是 PHY 掉到 MCS 0 并锁死；5.3 是 PHY 还在高 MCS，但主机来不及把帧送进协议栈 / ACK 质量差，TCP 窗口起不来。

对照（2026-09-06 刷入含 5.1/5.2 修复的 `boot.img` 之后）：

| 场景 | 下载 | 上传 | RX PHY |
|------|------|------|--------|
| HUD **关**，5 GHz | **100–103 Mbps** | ~43 Mbps | MCS 7 / 150 |
| **熄屏**（确认 `screen off`），5 GHz | **103 Mbps** | ~44 Mbps | MCS 7 / 150 |
| HUD **亮屏绘制**，5 GHz | **~6 Mbps** | ~21 Mbps | 仍常为 MCS 6–7 |
| HUD 开，2.4 GHz | 一次测到 **93 Mbps** | ~50 Mbps | MCS 7；另一次只有 ~6 Mbps（不稳定） |

亮屏时 `vince-status` 的 `ps` 累计 CPU 约 **70–80%**（单进程）。实现是 1080p ARGB 往 `/dev/fb0` 拷（`present()` 按 32 像素条带 `write`）。主循环空闲预算曾是 **33 ms（约 30 Hz）**。即使后来改成 100 ms + `nice 10`，单实例亮屏 5 GHz 下载仍约 6 Mbps。

熄屏后主循环 `budget = 1s` 且 `hud_dirty = 0`，不再 blit。`ps` 的 `%CPU` 仍可能显示 70%——那是**进程启动以来的平均值**，不是瞬时；不要用它判断熄屏后是否还在画。

电源键会 **toggle**。测熄屏必须看 `dmesg` 最后一行是 `screen off` 还是 `screen on`。按一次电源键如果当时已经是灭的，会变成亮。

### 5.4 BA/AMPDU 窗口与 RX 硬中断（驱动，已改，效果与 5.2/5.3 纠缠）

原始 wcn36xx：

- `WCN36XX_AGGR_BUFFER_SIZE` = 64，但 `win_size` 是 `u8`，曾误改成 256 → 溢出成 0（编译警告 `-Woverflow`）。现为 **128**。
- `BA_THRESHOLD_HIGH` 128 → 256，`MAX_BA_BUFFERS` 2560 → 4096。
- RX IRQ 从硬中断里直接 `wcn36xx_dxe_rx_frame()` 改为 `request_threaded_irq(..., IRQF_TRIGGER_HIGH | IRQF_ONESHOT)`。

热加载该模块并**重启**后，HUD 关闭时下载从 ~0.3 Mbps 升到 ~98 Mbps。热加载后反复切网，性能会掉，需要干净重启或重关联。  
`IRQF_ONESHOT` 加在 **Level High** 中断上：线程跑完才 unmask。HUD 亮屏时线程被推迟，理论上会加重 DXE 环积压。目前没有单独把 ONESHOT 和 blit 拆开做 A/B，不能断言「ONESHOT 是 6 Mbps 的主因」。

DXE：RX low 环 **512** 描述符，RX high 40。`GFP_ATOMIC` 分配失败会静默丢掉该描述符里的帧。内存充裕时不太像主因。

### 5.5 IMPS / BMPS（驱动策略）

注释里写过：固件 BMPS + mac80211 PS 会把 TX 卡在几十 KB/s。`wifi.powersave=2`，`SUPPORTS_PS` 未开。  
`IEEE80211_CONF_CHANGE_IDLE` 时仍可能 `enter_imps`。关联后进 IMPS 与 MCS 0 是否有关，没有单独对照；补丁里改为关联空闲时 **不再 enter_imps**，只在离开 IDLE 时 `exit_imps`。

---

## 6. 中断与 CPU 布局（客观数据）

一次空闲快照：

```text
wcn36xx_tx : GIC-0 177 Level   计数约 2.8e4，全部在 CPU0
wcn36xx_rx : GIC-0 178 Level   计数约 6.8e5，全部在 CPU0
```

`smp_affinity` 为 `ff`（允许 0–7），但实际没有散开。HUD blit 也在 CPU 上走缓存/内存；和 RX 软中断挤在同一颗 A53 上时，延迟会进 ACK 预算。

`/proc/net/softnet_stat`：几乎所有包在 CPU0 第一列处理，其它 CPU 接近 0。这和 IRQ 亲和一致，不是「八核在并行收包」。

---

## 7. 时间线（2026-09-06，同一天）

数字均为 LAN iperf3，`-P 4`，接收端显示的 bitrate。环境：上述 AP，本机 `192.168.1.148`。

| 阶段 | 条件 | 5G 下载 | 5G RX `iw` | 备注 |
|------|------|---------|------------|------|
| 修复前基线 | HUD 开，未改 BA/IRQ | ~0.35–0.84 Mbps | MCS 0 | TX ~12 Mbps |
| 热加载 0007 后某次 | 2.4 GHz，HUD 关 | ~109 Mbps | MCS 7 | 随后反复切网又掉 |
| 重启后验收 | HUD 关 | 2.4G 98 / 5G 92 Mbps | MCS 7 | TX 2.4G 57 / 5G 41 Mbps |
| HUD 熄屏锁 `powersave` | 不重连 | ~0.2 Mbps | MCS 0 | ping 1–1.6 s |
| `schedutil` + 重关联 | HUD 关 | ~100 Mbps | MCS 7 | ping 2–3 ms |
| 刷入含 HUD/HT 修复的 boot 后 | **亮屏 HUD** | ~6 Mbps | PHY 常仍 MCS 6–7 | TCP Retr 高 |
| 同上 | **熄屏** | **103 Mbps** | MCS 7 / 150 | ping 2–5 ms |
| 同上 | HUD 进程杀掉 | **100–103 Mbps** | MCS 7 | 与熄屏同量级 |

2.4 GHz 在 HUD 开着时有一次 93 Mbps、有一次 ~6 Mbps，**重复性不如 5 GHz 熄屏那组**。不要用单次 2.4 GHz 数字下结论。

---

## 8. 已落地的改动

| 位置 | 做什么 |
|------|--------|
| `patches/linux/0006-wcn36xx-5ghz-ht-rates.patch` | 5 GHz HT、OFDM 位图、关 PS、`ampdu_density` 8、MIMO PS no-limit |
| `patches/linux/0007-wcn36xx-rx-throughput.patch` | BA 窗口、threaded RX IRQ；`AGGR_BUFFER_SIZE` 必须 ≤255 |
| `patches/linux/0008-wcn36xx-ht-bss-no-imps.patch` | 第一次 BSS 也报 HT/11N；不 enter_imps |
| `linux/drivers/net/wireless/ath/wcn36xx/smd.c` | `sta==NULL` 时若 wiphy 该 band 支持 HT → `nw_type=11N`、`ht=1` |
| `initramfs/vince-status.c` | **禁止**熄屏写 `powersave`；后来还有降帧/`nice 10`（亮屏 5G 仍约 6 Mbps） |
| `rootfs-overlay/.../vince-wifi-tune.sh` | 关 GRO、加大 `netdev_max_backlog`/`rmem`、写 `schedutil` |
| `rootfs-overlay/usr/local/sbin/vince-wifi-watchdog.sh` + `vince-wifi-watchdog.service` | 2026-11-27：每 15 s 看 `iw` 的 RX，连续 4 次 MCS 0 就 `nmcli connection up` 当前连接；冷却 300 s，重关联没稳住则翻倍到最多 3600 s；日志写 `/dev/kmsg`（`dmesg \| grep vince-wifi-watchdog`） |

看门狗只看 MCS，不看字节数：卡在 MCS 0 时每 15 s 只收到 17–53 KB，和空闲背景流量（16–35 KB）分不开。2026-11-27 实测：重启后 RX 又落到 MCS 0（约 38 KB/s），看门狗约 60 s 后重关联，RX 回到 MCS 7 40 MHz，下载约 520 KB/s 起。

注意：`make O=$KBUILD_OUTPUT M=drivers/net/wireless/ath/wcn36xx` 产出的 `.ko` 在 **源码树** `linux/drivers/.../wcn36xx.ko`，不一定更新 `out/kernel/` 或 `out/modules/`。`build-initramfs.sh` 从 `out/modules` 拷模块进 overlay。曾经把旧 md5 `32180cd0…` 的 ko 刷进设备，新逻辑（`e3523f6d…`）没生效，`config bss` 仍先 `ht=0`。要以 `md5sum` 和 `dmesg` 为准。

---

## 9. 还没解决什么

1. **亮屏时 5 GHz TCP 下载约 6 Mbps（PHY 常仍 MCS 5–7）。** 熄屏约 100 Mbps。
2. 2026-09-06 晚已排除「HUD blit 抢 CPU」作为这一档的主因：`irq/82-wcn36xx_rx` 已是 FIFO 50；`kill -STOP` 冻住 HUD（scanout 仍在）下载仍 6.29 Mbps，和 HUD 继续画几乎一样。主因是 **MDSS video-mode 扫 WC fb + MDP ALWAYS 投票 6.4 GB/s，WCNSS 在 ICC 里没有 DXE master**。
3. 把 `wcn36xx_rx` 绑到 CPU7 **更差**（1.7 Mbps，8 s 内 IRQ 只跳 ~100 次）。`IRQF_ONESHOT` + Level 不能靠 affinity 修。
4. `vince-wifi-tune.service` 实际是 disabled、脚本无 `+x`；GRO 仍 on。不是 6 Mbps 主因。
5. 2.4 GHz 在 HUD 开着时结果不稳定。
6. AP 锁 MCS 0 之后必须重关联；驱动侧没有 kick BA / 重协商。现在由 `vince-wifi-watchdog` 自动重关联（会断网几秒），根因仍未修。

内核方案（NAPI、MDP 投票、WCSS ICC）见 [wcn36xx-rx-kernel-fix-plan.md](wcn36xx-rx-kernel-fix-plan.md)。

把「Wi-Fi 修好了」说成全场景成立是不准确的。准确说法：

- **灭屏当服务器用：下行约 100 Mbps，PHY MCS 7，governor 不再被锁 652 MHz，第一次 BSS 不再先配 11A。**
- **面板亮着（即使 HUD 被 SIGSTOP）：5 GHz 下载仍差约一个数量级。**

---

## 10. 复现与验收（给后来的人）

灭屏验收（应接近 100 Mbps 下载）：

```bash
# 确认最后一条是 screen off，不是 on
dmesg | grep -E 'screen off|screen on' | tail -1
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor   # 应为 schedutil
iw dev wlan0 link
iperf3 -c <主机> -t 20 -P 4 -R
```

亮屏对照（预期下载明显变差）：

```bash
pgrep -a vince-status
iperf3 -c <主机> -t 15 -P 4 -R
# 同时 watch iw / Retr
```

关联是否按 11N 起的：

```bash
dmesg | grep 'config bss'
# 期望全程 nw_type=3 ht=1，不要先出现 nw_type=0 ht=0
```

若 RX 已经是 `6.5 MBit/s MCS 0`，先检查 governor；再 `nmcli connection up <SSID>`，不要指望只杀 HUD 就能升速。

---

## 11. 相关文件

- 驱动：`linux/drivers/net/wireless/ath/wcn36xx/{main.c,smd.c,dxe.c,txrx.c,wcn36xx.h}`
- HUD：`initramfs/vince-status.c`（`cpu_idle_blank`、`present`、`HUD_IDLE_OFF_NS` = 600 s）
- 开机：`rootfs-overlay/usr/local/sbin/display-unblank.sh` → `exec /usr/local/sbin/vince-status`
- NM：`rootfs-overlay/etc/NetworkManager/conf.d/99-vince-wifi.conf`（`wifi.powersave=2`）
- 补丁：`patches/linux/0006-*.patch`、`0007-*.patch`、`0008-*.patch`
- 内核修复方案：[wcn36xx-rx-kernel-fix-plan.md](wcn36xx-rx-kernel-fix-plan.md)
