#!/bin/sh
# Load container NAT after sysinit. Do not load br_netfilter (oops'd
# in brnf_init_net at boot). dockerd uses nftables + xt_MASQUERADE.
set -eu
modprobe overlay 2>/dev/null || true
modprobe nf_tables 2>/dev/null || true
modprobe nf_nat 2>/dev/null || true
modprobe nft_nat 2>/dev/null || true
modprobe nft_masq 2>/dev/null || true
modprobe xt_nat 2>/dev/null || true
modprobe xt_MASQUERADE 2>/dev/null || true
modprobe iptable_nat 2>/dev/null || true
exit 0
