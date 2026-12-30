#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Before KernelSU's soft reboot, which restarts Android but not the kernel. Stops our background
# script; service.sh starts a new one, which finds the Galaxy S24 driver still loaded.

# The manager's shell has other versions of grep and dmesg: use the phone's own shell.
[ -z "$ASH_STANDALONE" ] || exec env -u ASH_STANDALONE /system/bin/sh "$0" "$@"
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"

pid=$(cat "$STATE/run/pid" 2>/dev/null)
if [ -n "$pid" ] && grep -qa bin/airdrop.sh "/proc/$pid/cmdline" 2>/dev/null; then
	kill -- "-$pid"                             # it leads its own process group
	s24_driver_loaded && rm -f "$STATE/pending" # not a failed start
fi
exit 0
