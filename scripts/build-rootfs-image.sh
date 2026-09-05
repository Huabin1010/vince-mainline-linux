#!/usr/bin/env bash
# Pack out/rootfs into a sparse ext4 image for fastboot flash userdata.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS="${ROOTFS:-$ROOT/out/rootfs}"
IMAGE="${IMAGE:-$ROOT/out/rootfs.ext4}"
SPARSE="${SPARSE:-$ROOT/out/rootfs.img}"

[[ -d "$ROOTFS/bin" ]] || { echo "rootfs missing" >&2; exit 1; }

USED_MB=$(docker run --rm -v "$ROOTFS:/rootfs:ro" alpine:3.21 du -sm /rootfs | awk '{print $1}')
SIZE_MB=$(( USED_MB + 768 ))
if [[ "$SIZE_MB" -lt 1536 ]]; then SIZE_MB=1536; fi

echo "==> Creating ${SIZE_MB}MB ext4 from $ROOTFS"
rm -f "$IMAGE" "$SPARSE"
docker run --rm \
	-v "$ROOTFS:/rootfs:ro" \
	-v "$ROOT/out:/out" \
	-e SIZE_MB="$SIZE_MB" \
	alpine:3.21 \
	sh -c 'apk add -q e2fsprogs >/dev/null
		truncate -s "${SIZE_MB}M" /out/rootfs.ext4
		mkfs.ext4 -F -L rootfs -d /rootfs /out/rootfs.ext4 >/dev/null
		e2fsck -fy /out/rootfs.ext4 >/dev/null || true
	'

python3 - "$IMAGE" "$SPARSE" <<'PY'
"""Android sparse v1.0 from a raw ext4 image (skip zero blocks)."""
import os, struct, sys

MAGIC = 0xED26FF3A
BLK = 4096
src, dst = sys.argv[1], sys.argv[2]
size = os.path.getsize(src)
total = (size + BLK - 1) // BLK
chunks = []
with open(src, "rb") as f:
    data = b""
    data_start = None
    zeros = 0
    zero_start = None

    def flush_data():
        global data, data_start
        if data:
            chunks.append(("raw", data_start, data))
            data = b""
            data_start = None

    def flush_zero():
        global zeros, zero_start
        if zeros:
            chunks.append(("fill", zero_start, zeros))
            zeros = 0
            zero_start = None

    for i in range(total):
        blk = f.read(BLK)
        if len(blk) < BLK:
            blk = blk + b"\0" * (BLK - len(blk))
        is_zero = not any(blk)
        if is_zero:
            flush_data()
            if zero_start is None:
                zero_start = i
            zeros += 1
        else:
            flush_zero()
            if data_start is None:
                data_start = i
            data += blk
    flush_data()
    flush_zero()

hdr = struct.pack("<IHHHHIIII", MAGIC, 1, 0, 28, 12, BLK, total, len(chunks), 0)
with open(dst, "wb") as out:
    out.write(hdr)
    for kind, start, payload in chunks:
        if kind == "raw":
            n = len(payload) // BLK
            out.write(struct.pack("<HHII", 0xCAC1, 0, n, 12 + len(payload)))
            out.write(payload)
        else:
            n = payload
            out.write(struct.pack("<HHII", 0xCAC3, 0, n, 12))
print(f"    sparse {os.path.getsize(dst)} bytes, {len(chunks)} chunks, {total} blocks")
PY

ls -lh "$IMAGE" "$SPARSE"
echo "Flash: ./scripts/flash-ubuntu.sh"
