#!/usr/bin/env bash
# Switch adb/fastboot between Google platform-tools builds.
#
# Vince:
#   adb     — r37 (r28 1.0.40 stays unauthorized on Lineage 18 / Android 11)
#   fastboot — r28 talks to stock LK more reliably (but this AMD host still
#              needs scripts/fb-usb.py for flash)
set -euo pipefail

TOOLS="${ANDROID_TOOLS_ROOT:-$HOME/.local/android-tools}"
BIN="${LOCAL_BIN:-$HOME/.local/bin}"
ADB_LINK="$TOOLS/current-adb"
FB_LINK="$TOOLS/current-fastboot"

usage() {
	cat <<EOF
Usage: $(basename "$0") [status|list|old|new|rVERSION|probe]

  status     Show active adb/fastboot (default)
  list       Installed versions under $TOOLS
  old        adb=r37 + fastboot=r28  (Vince / Lineage USB debug)
  new        both r37.0.1
  r28.0.2    both that tree (adb will look unauthorized on this phone)
  r33.0.3
  r34.0.5
  probe      USB-reset then getvar product/kernel/serialno

Symlinks: $BIN/adb -> $ADB_LINK , $BIN/fastboot -> $FB_LINK
EOF
}

list_versions() {
	local d
	for d in "$TOOLS"/r*; do
		[[ -x "$d/fastboot" ]] || continue
		printf '    %-10s  %s\n' "$(basename "$d")" "$("$d/fastboot" --version 2>/dev/null | head -1)"
	done
}

active_status() {
	echo "adb:      $(command -v adb 2>/dev/null || echo missing) -> $(readlink -f "$BIN/adb" 2>/dev/null || true)"
	adb version 2>/dev/null | head -2 || true
	echo "fastboot: $(command -v fastboot 2>/dev/null || echo missing) -> $(readlink -f "$BIN/fastboot" 2>/dev/null || true)"
	fastboot --version 2>/dev/null | head -1 || true
	echo
	echo "Installed:"
	list_versions
}

link_tool() {
	local dest="$1" name="$2" link="$3"
	[[ -x "$dest/$name" ]] || {
		echo "error: missing $dest/$name" >&2
		exit 1
	}
	ln -sfn "$dest" "$link"
	ln -sfn "$link/$name" "$BIN/$name"
}

switch_to() {
	local name="$1"
	mkdir -p "$BIN"
	case "$name" in
	old)
		link_tool "$TOOLS/r37.0.1" adb "$ADB_LINK"
		link_tool "$TOOLS/r28.0.2" fastboot "$FB_LINK"
		echo "Switched to mixed: adb=r37.0.1 fastboot=r28.0.2"
		;;
	new|latest)
		link_tool "$TOOLS/r37.0.1" adb "$ADB_LINK"
		link_tool "$TOOLS/r37.0.1" fastboot "$FB_LINK"
		echo "Switched to r37.0.1"
		;;
	r*)
		link_tool "$TOOLS/$name" adb "$ADB_LINK"
		link_tool "$TOOLS/$name" fastboot "$FB_LINK"
		echo "Switched to $name"
		;;
	*)
		echo "unknown $name" >&2
		exit 1
		;;
	esac
	hash -r 2>/dev/null || true
	active_status
}

probe() {
	local fb
	fb="$(command -v fastboot)"
	killall -9 fastboot 2>/dev/null || true
	if command -v usbreset >/dev/null; then
		usbreset "Android" >/dev/null 2>&1 || true
		sleep 1
	fi
	echo "==> $fb"
	"$fb" --version | head -1
	timeout 5 "$fb" devices || true
	for v in product kernel serialno; do
		echo "----- $v -----"
		timeout 6 "$fb" getvar "$v" || true
	done
}

cmd="${1:-status}"
case "$cmd" in
-h|--help|help) usage ;;
status) active_status ;;
list) list_versions ;;
probe) probe ;;
old|new|latest|r*) switch_to "$cmd" ;;
*)
	usage >&2
	exit 1
	;;
esac
