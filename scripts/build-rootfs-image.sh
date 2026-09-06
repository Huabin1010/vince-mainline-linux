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
ZERO = b"\0" * BLK
src, dst = sys.argv[1], sys.argv[2]
size = os.path.getsize(src)
total = (size + BLK - 1) // BLK
nchunks = 0

with open(src, "rb") as f, open(dst, "wb") as out:
    out.write(b"\0" * 28)
    buf = bytearray()
    zeros = 0

    def flush_raw():
        global nchunks, buf
        if not buf:
            return
        n = len(buf) // BLK
        out.write(struct.pack("<HHII", 0xCAC1, 0, n, 12 + len(buf)))
        out.write(buf)
        buf.clear()
        nchunks += 1

    def flush_fill():
        global nchunks, zeros
        if not zeros:
            return
        out.write(struct.pack("<HHII", 0xCAC3, 0, zeros, 12))
        zeros = 0
        nchunks += 1

    for i in range(total):
        blk = f.read(BLK)
        if len(blk) < BLK:
            blk = blk + ZERO[: BLK - len(blk)]
        if blk == ZERO:
            flush_raw()
            zeros += 1
        else:
            flush_fill()
            buf.extend(blk)
            # keep memory bounded
            if len(buf) >= 16 * 1024 * 1024:
                flush_raw()
    flush_raw()
    flush_fill()
    out.seek(0)
    out.write(struct.pack("<IHHHHIIII", MAGIC, 1, 0, 28, 12, BLK, total, nchunks, 0))

print(f"    sparse {os.path.getsize(dst)} bytes, {nchunks} chunks, {total} blocks")
PY

ls -lh "$IMAGE" "$SPARSE"
echo "Flash: ./scripts/flash-ubuntu.sh"
