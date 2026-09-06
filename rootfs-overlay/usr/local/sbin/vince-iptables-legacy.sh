#!/bin/sh
# Ubuntu 26 defaults to iptables-nft; our kernel ships xt_* legacy modules only.
set -eu
for cmd in iptables ip6tables; do
	if [ -x "/usr/sbin/${cmd}-legacy" ]; then
		update-alternatives --set "$cmd" "/usr/sbin/${cmd}-legacy" 2>/dev/null || true
	fi
done
depmod -a "$(uname -r)" 2>/dev/null || true
