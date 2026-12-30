#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# After post-fs-data.sh, while Android starts: leaves bin/airdrop.sh running in the background.

# The manager's shell has other versions of grep and dmesg: use the phone's own shell.
[ -z "$ASH_STANDALONE" ] || exec env -u ASH_STANDALONE /system/bin/sh "$0" "$@"
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"

if ! started_with_the_phone; then
	set_status "off (KernelSU was started after Android)"
	exit 0
fi
# no options for sh here: the phone's nsenter would take them for its own
setsid nsenter -t 1 -m sh "$MODDIR/bin/airdrop.sh" </dev/null >/dev/null 2>&1 &
