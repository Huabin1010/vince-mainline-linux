#!/bin/sh
# Mesa/Freedreno lives on userdata, not in the 16MiB boot image.
# Wait for IPv4 (network-online is a 5s fake), force IPv4 (IPv6 DAD fails
# on this LAN), then apt from Tuna so vince-status-gl can use Adreno.
set -eu

klog() { echo "$1" > /dev/kmsg 2>/dev/null || true; }

have_mesa() {
	[ -e /usr/lib/aarch64-linux-gnu/libGLESv2.so.2 ] &&
		[ -e /usr/lib/aarch64-linux-gnu/libgbm.so.1 ]
}

if have_mesa; then
	klog "vince-gpu-libs: mesa already present"
	exit 0
fi

wait_ipv4() {
	i=0
	while [ "$i" -lt 90 ]; do
		if ip -4 addr show dev wlan0 2>/dev/null | grep -q 'inet '; then
			if ip -4 route show default | grep -q .; then
				return 0
			fi
		fi
		sleep 2
		i=$((i + 1))
	done
	return 1
}

klog "vince-gpu-libs: waiting for wlan0 IPv4"
if ! wait_ipv4; then
	klog "vince-gpu-libs: no IPv4 on wlan0"
	exit 1
fi

mkdir -p /etc/apt/apt.conf.d /etc/apt/sources.list.d
cat > /etc/apt/apt.conf.d/99-vince-ipv4 <<'EOF'
Acquire::ForceIPv4 "true";
EOF
cat > /etc/apt/sources.list.d/vince-tuna.list <<'EOF'
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports resolute main universe
deb http://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports resolute-updates main universe
EOF

export DEBIAN_FRONTEND=noninteractive
klog "vince-gpu-libs: apt-get update"
if ! apt-get update -qq; then
	klog "vince-gpu-libs: apt-get update failed"
	exit 1
fi
if ! apt-get install -y --no-install-recommends \
	libegl1 libgles2 libgbm1 libdrm2 libexpat1 mesa-libgallium; then
	apt-get install -y --no-install-recommends \
		libegl1 libgles2 libgbm1 libdrm2 libexpat1 libgl1-mesa-dri || {
		klog "vince-gpu-libs: apt-get install failed"
		exit 1
	}
fi
if ! have_mesa; then
	klog "vince-gpu-libs: packages installed but GLESv2/gbm missing"
	exit 1
fi
klog "vince-gpu-libs: mesa installed, restarting HUD"
systemctl restart display-unblank.service || true
exit 0
