**语言：** [English](../wcn36xx-rx-kernel-fix-plan.md) | 简体中文

# WCN3660B 亮屏下行 ~6 Mbps：内核修复方案

记录日期：2026-09-06 晚。  
机器 / 内核 / 固件：与 [wcn36xx-rx-mcs0-hud.md](wcn36xx-rx-mcs0-hud.md) 相同。  
本文是**今晚连上设备后的对照实验 + 按补丁拆开的内核方案**。不重复已经落地的 11A / `powersave` / BA 窗口那几层（见原笔记第 5.1、5.2、0006–0008）。

目标（亮屏当桌面用）：

- 5 GHz `iperf3 -P 4 -R` **≥ 80 Mbps**（灭屏基线 ~100 Mbps 的 80%）
- `iw` RX 保持 **MCS 6–7 / 40 MHz**，不要掉进 `6.5 MBit/s MCS 0` 再锁死
- 灭屏回归不能掉到 100 Mbps 以下

---

## 0. 今晚现场结论（必须先改掉的认知）

原先第 5.3 节把「亮屏 6 Mbps」写成 **HUD 整帧 blit 抢 CPU / 内存**。今晚把 blit 和 scanout 拆开之后，这个归因不成立。

同一台机、同一 AP `CMCC-9ff4-5G`（5180 MHz）、iperf3 `-t 8 -P 4 -R`、主机 `192.168.1.148`：

| 编号 | 条件 | 下载（receiver） | Retr | 测后 RX PHY | RX IRQ（8 s 增量） |
|------|------|------------------|------|-------------|-------------------|
| A | **熄屏**，IRQ 默认 CPU0 | **99.7 Mbps** | 1037 | MCS 7 / 150 | ~4.4e4，全在 CPU0 |
| B1 | 亮屏，HUD 在画，IRQ CPU0 | **6.42 Mbps** | 459 | MCS 5 / 40 | ~5.5e4，全在 CPU0 |
| STOP | 亮屏，`kill -STOP` HUD（画面冻住，scanout 仍在） | **6.29 Mbps** | 437 | 测后 MCS 7 | — |
| CONT | 同上关联，HUD 继续跑 | **6.29 Mbps** | 429 | MCS 6 / 40 | — |
| C1 | 亮屏 + `smp_affinity=CPU7` | **1.70 Mbps** | 14 | 仍 MCS 7 / 150 | CPU7 只有 ~96 次 |

其它硬数据：

1. `config bss` 三次都是 `nw_type=3 ht=1`（0008 已生效）。
2. `irq/82-wcn36xx_rx` 已经是 **SCHED_FIFO pri 50**。HUD 是 `nice 10` SCHED_OTHER，**抢不到**这条线程。把 HUD 设 `SCHED_IDLE` 也救不了。
3. GIC 是 `qcom,msm-qgic2`。IRQ 82 的 `smp_affinity=0-7`，但 `effective_affinity=0`。
4. 把 82/81 绑到 CPU7 后，线程确实跑到 CPU7，但 **RX 中断几乎停跳**（正常 ~55k/8s → ~100/8s）。`IRQF_ONESHOT` + Level High **不能靠绑核绕过**。
5. `wlan0` `rx_dropped=0`，`softnet` 第二列 0。主机协议栈没记账丢包；慢的是 **固件 DXE 来不及搬走 / TCP 窗口起不来**。
6. 灭屏 Retr/MB ≈ 10.5；亮屏 ≈ 61。相对丢包大约 6 倍，但绝对吞吐被卡在 ~6 Mbps。
7. interconnect：`display-subsystem` 在 `mas_snoc_bimc_0` / `slv_ebi` 上 **ALWAYS 投票 peak 6400 MB/s**；`slv_wcss` **avg=0 peak=0**。WCNSS DXE **在 msm8953 ICC 里根本没有 master 节点**。
8. `vince-wifi-tune.service` **disabled**，脚本也没有 `+x`。GRO 仍 on，`netdev_max_backlog=1000`。这是用户态疏漏，不是 6 Mbps 主因（灭屏已经能跑满）。

修正后的 5.3：

> 亮屏 6 Mbps 的充分条件是 **MDSS video-mode 在扫 1080×2160 的 WC framebuffer**（TD4310 是 video mode，不是 cmd mode）。HUD 的 CPU blit 是叠加项，**冻住 HUD 之后下载数字几乎不变**。MDP 以 ALWAYS_TAG 要走 6.4 GB/s，Pronto DXE 没有对应的 NoC 投票，BIMC/SNOC 上被饿死。主机 `iw` 仍常显示 MCS 6–7，说明 802.11 ACK / 固件 RA 多数时候还在高速率；差的是 **DMA 到主机的 MSDU**。

灭屏关掉 MDP 投票 → DXE 立刻能搬 → ~100 Mbps。这和「杀 HUD / 熄屏都到 100 Mbps」的旧对照兼容：熄屏一定停 scanout；杀 HUD 是否停 scanout 取决于 drm/fb 关 fd 时有没有 blank，不要再用「杀进程」代替 `dmesg | grep screen off`。

---

## 1. 数据面现在怎么走（以及为什么会堵）

```
AP ──802.11 AMPDU──► WCN3660B 固件
                       │  固件自己回 ACK / BA（SIFS 内，不经过 Linux）
                       ▼
                    DXE RX_L 环（512 描述符）  DMA → 主机 skb
                       │
                       ▼
              GIC SPI 146 / Linux IRQ 82  Level High
                       │
                       ▼  当前：request_threaded_irq(..., IRQF_ONESHOT)
              irq/82-wcn36xx_rx  (FIFO 50, 实际总在 CPU0)
                       │  wcn36xx_dxe_rx_frame()
                       │  GFP_ATOMIC alloc_skb 失败则静默丢掉该描述符里的帧
                       │  ieee80211_rx_irqsafe()  → mac80211 tasklet（又推迟一次）
                       ▼
                    TCP / GRO
```

堵点按优先级：

| 优先级 | 堵点 | 证据 |
|--------|------|------|
| P0 | MDP ALWAYS 6.4 GB/s vs WCSS 0 | interconnect_summary；熄屏/亮屏 100 vs 6；STOP HUD 仍 6 |
| P0 | 固件环满对主机不可见 | `rx_dropped=0` 但 TCP Retr/MB ×6 |
| P1 | `IRQF_ONESHOT`：线程跑完才 unmask Level IRQ | 绑 CPU7 后 IRQ 计数塌掉 |
| P1 | `ieee80211_rx_irqsafe` 从线程里调用，再进 tasklet | 多一跳调度；没有 GRO 聚合 |
| P2 | `wcn36xx_rx_handle_packets()` 持 `spin_lock` 做 `alloc_skb`+`ieee80211_rx_*` | 拉长关中断窗口 |
| P2 | fbdev 后备是 `MSM_BO_SCANOUT \| MSM_BO_WC` | HUD `write()` 是 WC store；今晚证明它不是 6 Mbps 主因 |
| P3 | AP 锁 MCS 0 后不爬升 | 旧笔记 5.2；驱动没有 BA kick |

不要再把「来不及在 SIFS 里回 802.11 ACK」当成亮屏 6 Mbps 的主叙事。那是 652 MHz `powersave` 锁 MCS 0 时的模型。亮屏场景 PHY 经常还在 MCS 5–7。

---

## 2. 补丁怎么切（一次只验证一层）

内核树已经直接改在 `linux/` 里；`patches/linux/0006–0008` 是备忘。新改动同样：先改树，再导出 `0009…`。

编：`./scripts/build-kernel.sh && ./scripts/build-bootimg.sh`。  
模块热加载不可靠（旧笔记：反复切网会掉，要以干净重启 + `md5sum` + `config bss` 为准）。

### 建议落地顺序

```
Sprint 1（一张 boot.img，先回答「是不是总线」）
  0009  wcn36xx：NAPI RX + 可见计数器 + 去掉 ONESHOT
  0011  mdp5：把写死的 6400 MB/s 改成按 mode 计算（默认 ~800）
        带 module param 方便亮屏 A/B

Sprint 2（若 Sprint 1 亮屏仍 < 40 Mbps）
  0010  msm8953 ICC 补 WCSS master + wcn36xx 关联时投票

Sprint 3（兜底 / 体验）
  0012  msm_fbdev 真正的 cached shadow（减 WC 卡顿，不指望它单独拉到 100）
  0013  MCS0 过久则 DELBA/ADDBA 或提示重关联
  用户态：enable + chmod vince-wifi-tune.service
```

**禁止**在 0009 落地前再靠 `smp_affinity` 做产品方案。今晚 C1 已经证明这会把 RX 打残。

---

## 3. 补丁 0009：`wcn36xx` NAPI RX（必须）

文件：`linux/drivers/net/wireless/ath/wcn36xx/{dxe.c,dxe.h,txrx.c,main.c,wcn36xx.h,debug.c}`。

### 3.1 为什么要换掉 threaded ONESHOT

当前：

```c
request_threaded_irq(..., IRQF_TRIGGER_HIGH | IRQF_ONESHOT, "wcn36xx_rx", wcn);
/* hardirq 只 return IRQ_WAKE_THREAD，不清 DXE 状态 */
```

ONESHOT 的语义是：hardirq 返回后 **GIC 保持 mask**，直到 thread 返回。Level 线在 DXE 仍 pending 时会一直有效。这在「线程立刻跑」时能用；一旦线程被推迟、或 affinity 迁走、或 thread 与硬中断 CPU 不一致，就会出现今晚 C1：线在 mask 后面，计数不再涨，DXE 环堆死。

NAPI 是这类网卡的标准做法（ath10k/ath11k 都是 hardirq 清状态 → `napi_schedule` → poll 里限 budget 收包 → `napi_complete_done` 再开中断）。

### 3.2 目标 IRQ / NAPI 状态机

```
hardirq (IRQF_TRIGGER_HIGH, 不要 ONESHOT, 不要 threaded):
  int_src = DXE_INT_SRC_RAW
  若 RX_L/RX_H bit：
      清 INT_CLR / INT_DONE_CLR / INT_ED_CLR（只清 RX 通道）
      写 DXE_INT_MASK 关掉这两路（防 level 重入）
      napi_schedule(&wcn->napi)
  return IRQ_HANDLED

napi_poll(budget):
  在不持有 ch->lock 跨 ieee80211_rx 的前提下排空 RX_L 再 RX_H
  每个描述符：dma_unmap → 填新 skb → 把旧 skb 交给 ieee80211_rx_napi()
  若 GFP 失败：计数 rx_alloc_fail，复用旧 skb（现有行为），不要静默
  若 processed < budget 且环空：
      napi_complete_done()
      重新打开 DXE RX INT_MASK
      再读一次 INT_SRC，若已有新帧则 napi_schedule（防漏）
  return processed
```

TX 先保持现在的 `request_irq(wcn36xx_irq_tx_complete)`。不要一次改两边。

### 3.3 结构体

`struct wcn36xx` 增加：

```c
struct napi_struct napi;
struct net_device *napi_ndev;   /* alloc_netdev_dummy()，与 ath10k 相同 */
u64 rx_packets, rx_bytes;
u64 rx_alloc_fail;              /* GFP_ATOMIC / dma_map 失败 */
u64 rx_reused;                  /* 失败后复用旧 skb = 固件那一帧被丢 */
u64 rx_poll, rx_poll_complete;
u64 rx_irq;
atomic_t rx_ring_used_max;      /* 一次 poll 扫过的最大深度，看 512 够不够 */
```

`start()` 里 `netif_napi_add` + `napi_enable`；`stop()` 里反向。  
`ieee80211_alloc_hw` 之后就能建 dummy ndev。

### 3.4 `ieee80211_rx_irqsafe` → `ieee80211_rx_napi`

`txrx.c` 的 `wcn36xx_rx_skb()` 现在无条件 `ieee80211_rx_irqsafe()`。NAPI poll 已在 softirq/`bh` 上下文，应走：

```c
ieee80211_rx_napi(wcn->hw, NULL, skb, &wcn->napi);
```

这样 GRO 真正发生在收包路径上（现在 GRO 对 mac80211 irqsafe 路径基本是空的）。

`wcn36xx_rx_handle_packets()` 不要在 `spin_lock(&ch->lock)` 里调用 `ieee80211_rx_*`。锁只保护 DXE 环指针：取出 skb、填下一描述符、推进 `head_blk_ctl`，解锁后再 rx。A-MSDU 链（`wcn->amsdu`）也要放到 NAPI 串行上下文，不要和硬中断并发。

### 3.5 SKB 补给

`WCN36XX_PKT_SIZE` 的 `alloc_skb(..., GFP_ATOMIC)` 在 MDP 打满 BIMC 时更容易失败，失败即丢 802.11 帧。Sprint 1 先加计数；若 `rx_alloc_fail` 在亮屏 iperf 里明显上涨，Sprint 1.1 再加：

- 每环一个 `page_pool` 或预分配 `sk_buff` 列表（GFP_KERNEL 在 `start` 时填满）
- refill 失败时用 `napi_schedule` 延迟再试，而不是把 DXE 描述符标 VLD 指向已消费的旧缓冲（那是现在的静默丢包）

### 3.6 debugfs

现有 `bmps_switcher` / `dump` / `firmware_feat_caps`。加只读 `rx_stats`：

```
irq=… poll=… pkts=… bytes=… alloc_fail=… reused=… ring_max=…
```

没有这个文件，0011 的 A/B 只能靠 iperf，分不清是「NAPI 慢」还是「固件没把帧 DMA 过来」。

### 3.7 不要做的事

- 不要把 `WCN36XX_AGGR_BUFFER_SIZE` 再加到 256：它是 `u8`，会溢出成 0（0007 已经踩过）。
- 不要在 0009 里 `irq_set_affinity_hint(CPU7)`。NAPI 稳定后再说。
- 不要 `enable_irq_wake` 配 NAPI 时改变现有行为以外的东西。

---

## 4. 补丁 0011：MDP interconnect 投票（Sprint 1 一起带上）

文件：`linux/drivers/gpu/drm/msm/disp/mdp5/mdp5_kms.c`。

现状：

```c
icc_set_bw(path0, 0, MBps_to_icc(6400));
```

1080×2160×4×60 ≈ **560 MB/s** 像素流量。6.4 GB/s 是「把 BIMC 拉满以免 underflow」的锤子，tag 还是 `RPM_ALWAYS_TAG`。亮屏时这条路径永久占着 NoC 优先级；WCNSS 没有 master，只能吃剩的。

改法：

1. `mdp5_setup_interconnect()` 不要写死 6400。按 `fb` 分辨率 × bpp × fps × 1.5 裕量，上限仍可 6400。Vince 默认会落到 ~800–1200 MB/s。
2. 加 `mdp5.icc_mbps` module param（0 = 自动，>0 = 强制）。亮屏 A/B 不用重编：`modprobe mdp5 icc_mbps=6400` vs `800`。
3. 若自动值导致花屏 / underflow，再升，不要直接退回 6400。

风险：投票过低会 underflow。所以 param 必须有。验收时看 dmesg 有没有 `underrun`。

这是**今晚最可能一刀拉回亮屏吞吐的改动**。NAPI（0009）负责「帧到了主机之后要尽快进协议栈」；0011 负责「帧要能从 Pronto DMA 进来」。两刀都要，但 0011 针对的是 P0。

---

## 5. 补丁 0010：给 WCNSS DXE 一条真正的 ICC 路径（Sprint 2）

msm8953 的 ICC 只有 `SLV_WCSS`（配置口），**没有 `MAS_WCSS`**。msm8974 有 `SNOC_MAS_WCSS`（RPM id 30 那套）。不能在 8953 上瞎编 RPM master id，否则 RPM 会拒投票或投到错误端口。

步骤：

1. 从 vince 的 Lineage / CAF `msm-4.9` 里找 `msm_bus_board_8953.c` / `msm-bus-ids.h` 的 `MASTER_WCSS` / `MASTER_XML`。仓库 `reference/` 现在没有这份；需要的话从设备库存或 CAF 拉。
2. 在 `drivers/interconnect/qcom/msm8953.c` 增加 `mas_wcss`：`buswidth`、`qos_port`、links → `SNOC_INT_*` → `SNOC_BIMC_*` → `SLV_EBI`，全部抄下游表，不要猜。
3. DT（`overlays/.../msm8953-xiaomi-vince-local.dtsi` 的 `&wcnss_wifi`）：

   ```dts
   interconnects = <&snoc MAS_WCSS RPM_ACTIVE_TAG
                    &bimc SLV_EBI RPM_ACTIVE_TAG>;
   interconnect-names = "wcnss-mem";
   ```

4. `wcn36xx` probe：`devm_of_icc_get(dev, "wcnss-mem")`。关联成功 / 有流量时 `icc_set_bw(path, MBps_to_icc(150), MBps_to_icc(400))`；`stop` / 卸载时归零。150 Mbps PHY × 双向 + DMA 头，400 peak 留 AMPDU 突发。

若下游根本没有 WCSS BIMC master（有些 Pronto 走内部 XML 口），退化为：在 `wcn36xx` 里对 **已有的** `cpu0 → slv_ebi` 再投一笔 ACTIVE 票——这**救不了 DXE 优先级**，只能抬 BIMC 时钟。0011 把 6400 降下来之后，BIMC 时钟可能不够，这时这笔 CPU 票可以当补丁。把它写成 0010 的 fallback，用 DT 里有没有 `interconnects` 决定。

QoS：`mas_mdp` 现在是 `NOC_QOS_MODE_BYPASS`、`qos_port = 7`。WCSS master 不要 BYPASS 到比 MDP 更低；FIXED + `prio_level ≥ 1` 更接近「无线要在显示旁边活着」。具体 port 号必须对下游表。

---

## 6. 补丁 0012 / 0013（Sprint 3，非亮屏 6 Mbps 的主路径）

**0012 msm_fbdev cached shadow**

`msm_fbdev` 用了 `FB_GEN_DEFAULT_DEFERRED_SYSMEM_OPS`，但 `screen_buffer = msm_gem_get_vaddr(bo)`，而 bo 是 `MSM_BO_SCANOUT | MSM_BO_WC`。`write()` 等于 CPU 对 WC 显存做 store。应分配 cached `vzalloc` shadow，dirty worker 再拷到 GEM。HUD 会顺一点，对 6 Mbps **不是充分条件**（STOP 实验）。

**0013 MCS 0 恢复**

`iw` 连续 N 秒 `rate_id` 对应 HT20 MCS0，且 RSSI > −70 dBm：打一次 `DELBA`/`ADDBA`（已有 `wcn36xx_smd_*ba*`），再不行 `ieee80211_connection_loss` 让 NM 重关联。这是 652 MHz 锁死那类故障的兜底，不是亮屏 6 Mbps 的主修。

---

## 7. 验收矩阵（刷入后必须跑）

每条都要记：`dmesg screen`、`iw` RX、iperf receiver、Retr、`rx_stats`、`interconnect_summary` 里 display 的 peak。

| 场景 | 期望 Sprint 1 后 | 失败则 |
|------|------------------|--------|
| 熄屏 5 GHz `-P 4 -R` 12 s | ≥ 90 Mbps，MCS 7 | 0009 回退，检查 NAPI complete 漏中断 |
| 亮屏 + HUD 画，同一关联 | ≥ 80 Mbps，MCS ≥ 5 | 看 `rx_alloc_fail` / `reused`；若几乎为 0 而吞吐仍 6 → 纯总线，做 0010 |
| 亮屏 + `kill -STOP` HUD | 与上一行同量级 | 若 STOP 明显更好 → blit/WC 仍有份，提前做 0012 |
| 亮屏后 `icc_mbps=6400` | 应掉回 ~6 Mbps | 这是 0011 的负对照，证明是投票不是 NAPI |
| `config bss` | 全程 `nw_type=3 ht=1` | 0008 回归 |
| governor | 一直 `schedutil`，不要 652800 | 0005/HUD 回归 |
| 绑 IRQ 到 CPU7 | 不再塌成 ~100 irq/8s | 0009 取代 ONESHOT 的验收 |

测亮屏必须看 `dmesg | grep 'screen on'`，电源键是 toggle。

---

## 8. 用户态（顺手修，不要和内核混成一个「修好了」）

`rootfs-overlay/usr/local/sbin/vince-wifi-tune.sh` 现在是 `644` 且 service `disabled`。应 `chmod 755`、`WantedBy=multi-user.target` 真正 enable。内容保持：GRO 先别关着试 0009（NAPI 需要 GRO）；`netdev_max_backlog=5000`、`tcp_rmem`、`schedutil` 可以留。

HUD 降帧 / GLES 对 6 Mbps **不是阻塞项**。总线修完再优化耗电和输入延迟。

---

## 9. 风险

- NAPI 漏 `INT_MASK` 重开 → RX 卡死，SSH 会挂。hardirq 里必须先清 DXE 再 mask；poll 出口必须有「再读 INT_SRC」防窗。
- 0011 投票过低 → 花屏。param 可回 6400。
- 0010 RPM id 写错 → 静默无效或 RPM 报错。必须对下游表。
- 热加载 `wcn36xx.ko` 仍会把 BA/IRQ 状态搞乱。验收用整张 `boot.img`。

---

## 10. 相关代码（当前树）

Sprint 1 **已落地**（2026-09-06 晚）：`0009`、`0011` 已改进程树并编出 `.ko`。刷入 / 拷模块后重启验收。

- RX IRQ / 排环：`linux/drivers/net/wireless/ath/wcn36xx/dxe.c`（`wcn36xx_irq_rx_ready`、`wcn36xx_rx_napi_poll`）

- RX IRQ / 排环：`linux/drivers/net/wireless/ath/wcn36xx/dxe.c`（`wcn36xx_irq_rx_ready`、`wcn36xx_rx_handle_packets`）
- `ieee80211_rx_irqsafe`：`txrx.c` `wcn36xx_rx_skb()`
- MDP 6.4 GB/s：`linux/drivers/gpu/drm/msm/disp/mdp5/mdp5_kms.c` `mdp5_setup_interconnect()`
- 无 WCSS master：`linux/drivers/interconnect/qcom/msm8953.c`（仅 `slv_wcss`）
- fbdev WC：`linux/drivers/gpu/drm/msm/msm_fb.c` `msm_alloc_stolen_fb()`
- DT：`overlays/linux/arch/arm64/boot/dts/qcom/msm8953-xiaomi-vince-local.dtsi` `&wcnss_wifi`
- 已有补丁：`patches/linux/0006–0008`

实现 Sprint 1 时直接改这些文件，并新增 `patches/linux/0009-wcn36xx-rx-napi.patch`、`0011-mdp5-icc-bw.patch`。
