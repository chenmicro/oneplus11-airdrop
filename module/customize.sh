# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the KernelSU installer.

MODDIR=$MODPATH
. "$MODPATH/lib/common.sh"

manager_fits || abort "! Not installed: $WHY"
phone_fits || abort "! Not installed: $WHY"
[ -f "$MODPATH/fw/amss20.bin" ] ||
	abort "! Not installed: this zip has no Wi-Fi firmware. Add it with tools/add-firmware.sh first."
(cd "$MODPATH" && sha256sum -c SHA256SUMS >/dev/null 2>&1) ||
	abort "! Not installed: a file in the zip is damaged"

# the installer has already set the default permissions
set_perm "$MODPATH/bin/opflags" 0 0 0755
# a new version may try again after crashes, but stays off if you switched it off
grep -qxF "$OFF_BY_USER" "$STATE/off" 2>/dev/null || rm -f "$STATE/off"
grep -qxF "$OFF_BY_USER" "$STATE/speed_off" 2>/dev/null || rm -f "$STATE/speed_off"
rm -f "$STATE/failures" "$STATE/pending"
ui_print "- No partition is changed; every restart starts from the original Wi-Fi driver and firmware"
ui_print "- Restart the phone, unlock it, and wait about a minute"
