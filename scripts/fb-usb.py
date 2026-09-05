#!/usr/bin/env python3
"""Exclusive libusb fastboot for Vince (same AMD xHCI host as dagu).

Google fastboot hangs in usbfs_start_wait_urb / USBDEVFS_REAPURB.
A transfer whose length is a multiple of 512 needs a ZLP; this xHCI
never completes it. Send the last byte as its own URB.
"""
from __future__ import annotations

import argparse
import ctypes
import os
import struct
import sys
import time

VID, PID = 0x18D1, 0xD00D
EP_OUT, EP_IN = 0x01, 0x81
CMD_N = 64
SPARSE_MAGIC = 0xED26FF3A
CHUNK_RAW = 0xCAC1
CHUNK_FILL = 0xCAC2
CHUNK_DONT_CARE = 0xCAC3
CHUNK_CRC = 0xCAC4


class Libusb:
	def __init__(self) -> None:
		self.lib = ctypes.CDLL("libusb-1.0.so.0")
		self.lib.libusb_init.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
		self.lib.libusb_init.restype = ctypes.c_int
		self.lib.libusb_exit.argtypes = [ctypes.c_void_p]
		self.lib.libusb_open_device_with_vid_pid.argtypes = [
			ctypes.c_void_p,
			ctypes.c_uint16,
			ctypes.c_uint16,
		]
		self.lib.libusb_open_device_with_vid_pid.restype = ctypes.c_void_p
		self.lib.libusb_set_auto_detach_kernel_driver.argtypes = [ctypes.c_void_p, ctypes.c_int]
		self.lib.libusb_reset_device.argtypes = [ctypes.c_void_p]
		self.lib.libusb_reset_device.restype = ctypes.c_int
		self.lib.libusb_clear_halt.argtypes = [ctypes.c_void_p, ctypes.c_ubyte]
		self.lib.libusb_clear_halt.restype = ctypes.c_int
		self.lib.libusb_claim_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
		self.lib.libusb_claim_interface.restype = ctypes.c_int
		self.lib.libusb_release_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
		self.lib.libusb_close.argtypes = [ctypes.c_void_p]
		self.lib.libusb_bulk_transfer.argtypes = [
			ctypes.c_void_p,
			ctypes.c_ubyte,
			ctypes.c_void_p,
			ctypes.c_int,
			ctypes.POINTER(ctypes.c_int),
			ctypes.c_uint,
		]
		self.lib.libusb_bulk_transfer.restype = ctypes.c_int
		self.lib.libusb_strerror.argtypes = [ctypes.c_int]
		self.lib.libusb_strerror.restype = ctypes.c_char_p
		self.ctx = ctypes.c_void_p()
		self.h = ctypes.c_void_p()

	def err(self, rc: int) -> str:
		s = self.lib.libusb_strerror(rc)
		return s.decode() if s else str(rc)

	def open(self) -> None:
		rc = self.lib.libusb_init(ctypes.byref(self.ctx))
		if rc:
			raise SystemExit(f"libusb_init: {self.err(rc)}")
		self.h = self.lib.libusb_open_device_with_vid_pid(self.ctx, VID, PID)
		if not self.h:
			raise SystemExit("no 18d1:d00d fastboot device")
		self.lib.libusb_set_auto_detach_kernel_driver(self.h, 1)
		# Default: do not USB-reset a freshly entered LK. Reset drops
		# pending DATA and can leave Vince stuck in download.
		if os.environ.get("FB_USB_RESET", "0") == "1":
			self.lib.libusb_reset_device(self.h)
			self.lib.libusb_close(self.h)
			time.sleep(0.5)
			self.h = self.lib.libusb_open_device_with_vid_pid(self.ctx, VID, PID)
			if not self.h:
				raise SystemExit("reopen after reset failed")
			self.lib.libusb_set_auto_detach_kernel_driver(self.h, 1)
		rc = self.lib.libusb_claim_interface(self.h, 0)
		if rc:
			raise SystemExit(f"claim interface: {self.err(rc)}")
		# Do not clear_halt: it races with DATA on this LK.

	def close(self) -> None:
		if self.h:
			self.lib.libusb_release_interface(self.h, 0)
			self.lib.libusb_close(self.h)
			self.h = ctypes.c_void_p()
		if self.ctx:
			self.lib.libusb_exit(self.ctx)
			self.ctx = ctypes.c_void_p()

	def bulk(self, ep: int, data: bytes, timeout: int) -> bytes:
		n = ctypes.c_int()
		if ep & 0x80:
			# Request the exact size. A 4096-byte IN URB on this AMD xHCI
			# often never completes when the device only has a 64-byte pkt.
			buf = ctypes.create_string_buffer(len(data) if data else 64)
			rc = self.lib.libusb_bulk_transfer(
				self.h, ep, buf, len(buf), ctypes.byref(n), timeout
			)
			if rc:
				raise OSError(rc, self.err(rc))
			return buf.raw[: n.value]
		buf = ctypes.create_string_buffer(data, len(data))
		rc = self.lib.libusb_bulk_transfer(
			self.h, ep, buf, len(data), ctypes.byref(n), timeout
		)
		if rc:
			raise OSError(rc, self.err(rc))
		if n.value != len(data):
			raise OSError(f"short out {n.value}/{len(data)}")
		return b""

	def drain(self) -> None:
		while True:
			try:
				self.bulk(EP_IN, bytes(4096), 50)
			except OSError:
				return


class Fastboot:
	def __init__(self, usb: Libusb) -> None:
		self.usb = usb

	def cmd(self, s: str, timeout: int = 5000) -> str:
		raw = s.encode("ascii")
		if len(raw) > CMD_N:
			raise ValueError(s)
		# Vince LK: do not NUL-pad to 64. Trailing NULs after download:
		# are treated as payload and the DATA ack never arrives.
		self.usb.bulk(EP_OUT, raw, timeout)
		last = None
		for _ in range(5):
			try:
				pkt = self.usb.bulk(EP_IN, bytes(64), timeout)
			except OSError as e:
				last = e
				continue
			if len(pkt) < 4:
				raise SystemExit(f"short response {pkt!r}")
			tag = pkt[:4].decode("ascii", "replace")
			rest = pkt[4:].split(b"\x00", 1)[0].decode("ascii", "replace")
			if tag == "INFO":
				continue
			if tag in ("OKAY", "FAIL", "DATA"):
				if tag == "FAIL":
					raise SystemExit(f"FAIL {rest}")
				return tag + rest
			raise SystemExit(f"bad response {pkt!r}")
		raise SystemExit(f"no fastboot reply ({last})")

	def getvar(self, name: str) -> str:
		r = self.cmd("getvar:" + name)
		if not r.startswith("OKAY"):
			raise SystemExit(r)
		return r[4:]

	def send(self, data: bytes) -> None:
		n = len(data)
		if n < 1:
			raise SystemExit("empty payload")
		r = self.cmd(f"download:{n:08x}", timeout=10000)
		if not r.startswith("DATA"):
			raise SystemExit(f"expected DATA, got {r}")
		# Full 512-byte packets concatenate into one gadget usb_read.
		# A short packet (<512) ENDS the transfer. Only the last piece
		# may be short, and only if n is not a multiple of 512.
		mps = 512
		off = 0
		# If n is a multiple of 512, this AMD xHCI never sends a ZLP, so
		# LK's usb_read never returns. Split the last packet 511+1.
		split_last = n >= mps and (n % mps == 0)
		while off < n:
			left = n - off
			if split_last and left == mps:
				self.usb.bulk(EP_OUT, data[off : off + 511], 5000)
				off += 511
				continue
			piece = data[off : off + mps]
			self.usb.bulk(EP_OUT, piece, 5000)
			off += len(piece)
			if off % (1024 * 1024) < len(piece) or off == n:
				print(f"\r  {off}/{n}", end="", flush=True)
		print()
		ok = b""
		last = None
		for _ in range(8):
			try:
				ok = self.usb.bulk(EP_IN, bytes(64), 8000)
				break
			except OSError as e:
				last = e
				continue
		if not ok:
			raise SystemExit(f"download OKAY missing ({last})")
		tag = ok[:4].decode("ascii", "replace")
		if tag != "OKAY":
			raise SystemExit(f"download {ok!r}")

	def flash_blob(self, part: str, data: bytes) -> None:
		print(f"Sending '{part}' ({len(data) / 1024:.1f} KB)")
		self.send(data)
		print(f"Writing '{part}'")
		r = self.cmd("flash:" + part, timeout=600000)
		if not r.startswith("OKAY"):
			raise SystemExit(r)
		print("OKAY")

	def flash(self, part: str, data: bytes) -> None:
		if len(data) < 1:
			raise SystemExit("empty payload")
		# Do not getvar max-download-size on Vince LK (desyncs the pipe).
		limit = 0x4000000  # 64MiB pieces; Vince LK failed a 228MiB sparse write
		if is_sparse(data) and len(data) > limit:
			for i, piece in enumerate(split_sparse(data, limit), 1):
				print(f"==> sparse piece {i} ({len(piece) / 1024 / 1024:.1f} MiB)")
				self.flash_blob(part, piece)
			return
		if len(data) > limit:
			raise SystemExit(
				f"{path} is {len(data)} bytes > max-download-size {limit} "
				"(and is not a valid sparse image)"
			)
		self.flash_blob(part, data)

	def _max_download(self) -> int:
		try:
			raw = self.getvar("max-download-size").strip()
			return int(raw, 0)
		except Exception:
			return 0x10000000

	def erase(self, part: str) -> None:
		print(f"Erasing '{part}'")
		r = self.cmd("erase:" + part, timeout=120000)
		if not r.startswith("OKAY"):
			raise SystemExit(r)
		print("OKAY")

	def reboot(self) -> None:
		self.cmd("reboot")
		print("rebooting")


def is_sparse(data: bytes) -> bool:
	if len(data) < 28:
		return False
	magic, major, _minor, file_hdr_sz, chunk_hdr_sz = struct.unpack_from("<IHHHH", data, 0)
	return magic == SPARSE_MAGIC and major == 1 and file_hdr_sz == 28 and chunk_hdr_sz == 12


def parse_sparse(data: bytes) -> tuple[int, int, list[tuple[int, int, bytes]]]:
	_magic, _maj, _min, file_hdr_sz, chunk_hdr_sz, blk_sz, total_blks, total_chunks, _ck = (
		struct.unpack_from("<IHHHHIIII", data, 0)
	)
	chunks: list[tuple[int, int, bytes]] = []
	off = file_hdr_sz
	for _ in range(total_chunks):
		if off + 12 > len(data):
			raise SystemExit("truncated sparse chunk header")
		ctype, _res, chunk_sz, total_sz = struct.unpack_from("<HHII", data, off)
		if total_sz < chunk_hdr_sz or off + total_sz > len(data):
			raise SystemExit(
				f"bad sparse chunk type={ctype:#x} total_sz={total_sz} at {off}"
			)
		payload = data[off + chunk_hdr_sz : off + total_sz]
		chunks.append((ctype, chunk_sz, payload))
		off += total_sz
	return blk_sz, total_blks, chunks


def pack_sparse(blk_sz: int, total_blks: int, chunks: list[tuple[int, int, bytes]]) -> bytes:
	out = [struct.pack("<IHHHHIIII", SPARSE_MAGIC, 1, 0, 28, 12, blk_sz, total_blks, len(chunks), 0)]
	for ctype, chunk_sz, payload in chunks:
		out.append(struct.pack("<HHII", ctype, 0, chunk_sz, 12 + len(payload)))
		out.append(payload)
	return b"".join(out)


def split_sparse(data: bytes, limit: int) -> list[bytes]:
	blk_sz, total_blks, chunks = parse_sparse(data)
	# leave room for file header + a leading DONT_CARE + last-byte trick
	budget = max(limit - 64 * 1024, 256 * 1024)
	pieces: list[bytes] = []
	skipped = 0
	cur: list[tuple[int, int, bytes]] = []
	cur_bytes = 28

	def flush() -> None:
		nonlocal skipped, cur, cur_bytes
		if not cur:
			return
		built: list[tuple[int, int, bytes]] = []
		if skipped:
			built.append((CHUNK_DONT_CARE, skipped, b""))
		built.extend(cur)
		covered = skipped + sum(c[1] for c in cur)
		if covered < total_blks:
			built.append((CHUNK_DONT_CARE, total_blks - covered, b""))
		pieces.append(pack_sparse(blk_sz, total_blks, built))
		skipped += sum(c[1] for c in cur)
		cur = []
		cur_bytes = 28

	for chunk in chunks:
		need = 12 + len(chunk[2])
		if cur and cur_bytes + need > budget:
			flush()
		if 28 + 12 + need > budget and not cur:
			raise SystemExit(f"sparse chunk {need} bytes bigger than download budget {budget}")
		cur.append(chunk)
		cur_bytes += need
	flush()
	return pieces


def main() -> int:
	p = argparse.ArgumentParser(prog="fb-usb.py")
	sub = p.add_subparsers(dest="op", required=True)
	sub.add_parser("devices")
	g = sub.add_parser("getvar")
	g.add_argument("name")
	f = sub.add_parser("flash")
	f.add_argument("part")
	f.add_argument("file")
	sub.add_parser("reboot")
	e = sub.add_parser("erase")
	e.add_argument("part")
	ns = p.parse_args()

	usb = Libusb()
	payload = b""
	if ns.op == "flash":
		if not os.path.isfile(ns.file):
			raise SystemExit(f"missing {ns.file}")
		payload = open(ns.file, "rb").read()

	if ns.op == "devices":
		try:
			usb.open()
		except SystemExit:
			return 0
		try:
			fb = Fastboot(usb)
			sn = fb.getvar("serialno") or "?"
			print(f"{sn}\tfastboot")
		finally:
			usb.close()
		return 0

	usb.open()
	try:
		fb = Fastboot(usb)
		if ns.op == "getvar":
			print(f"{ns.name}: {fb.getvar(ns.name)}")
		elif ns.op == "flash":
			fb.flash(ns.part, payload)
		elif ns.op == "reboot":
			fb.reboot()
		elif ns.op == "erase":
			fb.erase(ns.part)
	finally:
		usb.close()
	return 0


if __name__ == "__main__":
	sys.exit(main())
