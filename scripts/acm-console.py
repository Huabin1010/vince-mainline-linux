#!/usr/bin/env python3
"""Open Vince ACM ports after the dual-ACM boot.

  ttyACM0  kernel console (logs, echo-only)
  ttyACM1  vince-acm-sh / bash  (type commands here)

Usage:
  python3 scripts/acm-console.py          # dump ACM0 logs 8s
  python3 scripts/acm-console.py shell    # interactive ACM1
"""
from __future__ import annotations

import os
import select
import sys
import termios
import time
import tty


def acms() -> list[str]:
	devs = []
	for n in range(8):
		p = f"/dev/ttyACM{n}"
		if os.path.exists(p):
			devs.append(p)
	return devs


def raw_open(path: str) -> int:
	fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
	attr = termios.tcgetattr(fd)
	tty.setraw(fd, termios.TCSANOW)
	# keep CLOCAL-ish on host
	iflag, oflag, cflag, lflag, ispeed, ospeed, cc = termios.tcgetattr(fd)
	cflag |= termios.CREAD | termios.CLOCAL
	termios.tcsetattr(fd, termios.TCSANOW, [iflag, oflag, cflag, lflag, ispeed, ospeed, cc])
	return fd


def dump_logs(seconds: float = 8.0) -> None:
	devs = acms()
	if not devs:
		raise SystemExit("no /dev/ttyACM*")
	print(f"ACM devices: {devs}", file=sys.stderr)
	print(f"dumping {devs[0]} (kernel console) for {seconds:.0f}s …", file=sys.stderr)
	fd = raw_open(devs[0])
	t0 = time.time()
	try:
		while time.time() - t0 < seconds:
			r, _, _ = select.select([fd], [], [], 0.2)
			if fd in r:
				try:
					chunk = os.read(fd, 4096)
				except BlockingIOError:
					continue
				if chunk:
					sys.stdout.buffer.write(chunk)
					sys.stdout.buffer.flush()
	finally:
		os.close(fd)


def shell() -> None:
	devs = acms()
	if not devs:
		raise SystemExit("no /dev/ttyACM*")
	path = devs[1] if len(devs) > 1 else devs[0]
	print(f"interactive {path}  (Ctrl-C local, ~. to quit)", file=sys.stderr)
	fd = raw_open(path)
	stdin = sys.stdin.fileno()
	old = termios.tcgetattr(stdin)
	tty.setraw(stdin)
	try:
		os.write(fd, b"\r\n")
		while True:
			r, _, _ = select.select([fd, stdin], [], [], 0.5)
			if fd in r:
				try:
					chunk = os.read(fd, 4096)
				except BlockingIOError:
					chunk = b""
				if chunk:
					sys.stdout.buffer.write(chunk)
					sys.stdout.buffer.flush()
			if stdin in r:
				data = os.read(stdin, 1024)
				if not data or data == b"\x1e":
					break
				os.write(fd, data)
	finally:
		termios.tcsetattr(stdin, termios.TCSANOW, old)
		os.close(fd)


if __name__ == "__main__":
	cmd = sys.argv[1] if len(sys.argv) > 1 else "log"
	if cmd in ("shell", "sh", "-"):
		shell()
	else:
		dump_logs()
