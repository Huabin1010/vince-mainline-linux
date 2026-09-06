#!/usr/bin/env bash
# Pack Android boot.img v0 for Xiaomi Redmi 5 Plus (vince / MSM8953).
#
# pmOS deviceinfo: --base 0x80000000, pagesize 2048, append DTB.
# Stock ramdisk_offset is 0x01000000 (16 MiB). Linux 7.0 uncompressed
# Image can be ~40 MiB and would overwrite that ramdisk (gemini lesson).
# Put ramdisk at +64 MiB (0x04000000 → ramdisk@0x84000000).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

OUT="$ROOT/out"
KERNEL="$OUT/Image.gz"
DTB="$OUT/$DTB_NAME"
BOOTIMG="${BOOTIMG:-$OUT/boot.img}"
RAMDISK="${RAMDISK:-$OUT/initramfs.cpio.gz}"
IMAGE="${IMAGE:-$KBUILD_OUTPUT/arch/arm64/boot/Image}"

PAGESIZE=2048
KERNEL_OFFSET=0x00008000
RAMDISK_OFFSET=0x04000000
SECOND_OFFSET=0x00f00000
TAGS_OFFSET=0x00000100

# Last console= is /dev/console. tty0 last so fbcon shows kmsg on the
# panel once simplefb (then msm) registers. ttyGS0 stays a console for ACM.
# Do not put ttyMSM0 first. fw_devlink=off avoids DWC3 stall.
CMDLINE="${CMDLINE:-console=ttyGS0,115200 console=tty0 ignore_loglevel loglevel=8 clk_ignore_unused pd_ignore_unused fw_devlink=off nokaslr root=/dev/disk/by-partlabel/userdata rootwait rw}"

[[ -f "$KERNEL" ]] || { echo "missing $KERNEL — run scripts/build-kernel.sh first" >&2; exit 1; }
[[ -f "$DTB" ]] || { echo "missing $DTB — run scripts/build-kernel.sh first" >&2; exit 1; }

if [[ -f "$IMAGE" ]]; then
	img_size=$(stat -c%s "$IMAGE")
	gap=$((RAMDISK_OFFSET - KERNEL_OFFSET))
	if (( img_size >= gap )); then
		echo "error: uncompressed Image ${img_size} >= ramdisk gap ${gap}; raise RAMDISK_OFFSET" >&2
		exit 1
	fi
	echo "    Image ${img_size} bytes, ramdisk gap ${gap} (ok)"
fi

"$ROOT/scripts/build-initramfs.sh"
[[ -f "$RAMDISK" ]] || { echo "missing $RAMDISK" >&2; exit 1; }

mkdir -p "$OUT"
cat "$KERNEL" "$DTB" > "$OUT/Image.gz-dtb"

MKBOOTIMG="$(command -v mkbootimg || true)"
[[ -n "$MKBOOTIMG" ]] || { echo "mkbootimg not found; run scripts/setup-deps.sh" >&2; exit 1; }

echo "==> Packing $(basename "$BOOTIMG") (header v0, pagesize $PAGESIZE, Image.gz-dtb)"
"$MKBOOTIMG" \
	--kernel "$OUT/Image.gz-dtb" \
	--ramdisk "$RAMDISK" \
	--cmdline "$CMDLINE" \
	--pagesize "$PAGESIZE" \
	--base 0x80000000 \
	--kernel_offset "$KERNEL_OFFSET" \
	--ramdisk_offset "$RAMDISK_OFFSET" \
	--second_offset "$SECOND_OFFSET" \
	--tags_offset "$TAGS_OFFSET" \
	-o "$BOOTIMG"

python3 - "$BOOTIMG" "$PAGESIZE" <<'PY'
import struct, sys
p = sys.argv[1]
pagesize = int(sys.argv[2], 0)
d = open(p, "rb").read(48)
magic, ksize, kaddr, rsize, raddr, ssize, saddr, tags, hdr_pagesize = struct.unpack_from("<8s8I", d)
assert magic == b"ANDROID!", magic
assert kaddr == 0x80008000, hex(kaddr)
assert raddr == 0x84000000, hex(raddr)
assert tags == 0x80000100, hex(tags)
assert hdr_pagesize == pagesize, hdr_pagesize
print(f"    header OK  kernel@0x{kaddr:08x} ramdisk@0x{raddr:08x} tags@0x{tags:08x} pagesize={hdr_pagesize} k={ksize} r={rsize}")
PY

# AMD xHCI never sends a ZLP. Keep the image off a 512-byte boundary so
# fb-usb.py's last URB is a short packet and LK ends the download.
boot_bytes=$(stat -c%s "$BOOTIMG")
if (( boot_bytes % 512 == 0 )); then
	printf '\0' >> "$BOOTIMG"
	boot_bytes=$(stat -c%s "$BOOTIMG")
fi
if (( boot_bytes > 16777216 )); then
	echo "error: $BOOTIMG is $boot_bytes bytes; Vince boot partition is 16MiB" >&2
	exit 1
fi
ls -lh "$BOOTIMG"
echo "    $boot_bytes / 16777216 bytes"
echo "Try without flashing:  fastboot boot $BOOTIMG"
echo "Flash:                 python3 scripts/fb-usb.py flash boot $BOOTIMG"
