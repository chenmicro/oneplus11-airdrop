# SPDX-License-Identifier: GPL-2.0-only
# Paths and helpers shared by all scripts. The caller sets MODDIR first.
# Every path can be overridden from the environment, which is how the simulation tests run.

STATE=${STATE:-/data/adb/oneplus11_airdrop} # survives restarts
SYS=${SYS:-/sys}
MOUNTS=${MOUNTS:-/proc/mounts}

MOSEY=com.google.android.mosey
MOSEY_SERVICE=com.google.android.moseyservice.IMoseyService/default
GMS=com.google.android.gms

APP_LIST=${APP_LIST:-/my_stock/etc/config/app_v2.xml} # OnePlus's list of switched-off apps
OFF_BY_USER="switched off by you"
PCI_POWER=$SYS/bus/pci/devices/0000:01:00.0/power # the Wi-Fi chip
ORIGINAL_DRIVER=g36864a3d0b75                     # its scmversion

# The phone and build the module was made for.
NEED_MODEL=CPH2449
NEED_BUILD="CPH2449_17.0.1.200(EX01)"
NEED_KERNEL=5.15.197-android13-8-o-01222-g5db9a745ae6b

. "$MODDIR/lib/manager.sh"

mkdir -p "$STATE"
chmod 700 "$STATE"

log() {
	echo "$(date '+%m-%d %H:%M:%S') $*" >>"$STATE/log.txt"
	if [ "$(wc -c <"$STATE/log.txt")" -gt 60000 ]; then
		tail -n 300 "$STATE/log.txt" >"$STATE/log.new"
		mv "$STATE/log.new" "$STATE/log.txt"
	fi
}

set_status() {
	echo "$*" >"$STATE/status"
	show_on_card "$*"
}

driver_version() {
	cat "$SYS/module/kiwi_v2/scmversion" 2>/dev/null
}

s24_driver_loaded() {
	[ -e "$SYS/module/wonder" ]
}

# usage: app_info <package> versionCode|versionName
app_info() {
	dumpsys package "$1" | sed -n "s/^ *$2=\([^ ]*\).*/\1/p" | head -n 1
}

# The kernel modules only fit this exact phone and build. After a system update nothing is touched.
# On failure, WHY says what is different.
phone_fits() {
	if [ "$(getprop ro.product.model)" != "$NEED_MODEL" ]; then
		WHY="this phone is not a $NEED_MODEL"
	elif [ "$(getprop ro.build.display.id)" != "$NEED_BUILD" ]; then
		WHY="the system build is not $NEED_BUILD"
	elif [ "$(uname -r)" != "$NEED_KERNEL" ]; then
		WHY="the kernel is a different one"
	else
		return 0
	fi
	return 1
}
