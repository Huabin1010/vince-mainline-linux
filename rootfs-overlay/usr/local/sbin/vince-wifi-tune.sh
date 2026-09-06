#!/bin/sh
# Tune wlan0 for WCN3660B RX throughput (GRO off, larger netdev backlog).
set -eu
IF=wlan0
[ -d "/sys/class/net/$IF" ] || exit 0
ethtool -K "$IF" gro off 2>/dev/null || true
sysctl -w net.core.netdev_max_backlog=5000 >/dev/null 2>&1 || true
sysctl -w net.core.rmem_max=8388608 >/dev/null 2>&1 || true
sysctl -w net.ipv4.tcp_rmem='4096 262144 8388608' >/dev/null 2>&1 || true
for cpu in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_governor; do
	[ -w "$cpu" ] || continue
	echo schedutil > "$cpu" 2>/dev/null || true
done
