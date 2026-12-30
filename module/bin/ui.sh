# SPDX-License-Identifier: GPL-2.0-only
# Commands for the module's page.   usage: ui.sh status|details|log|toggle|speed|restart

MODDIR=${0%/*}/..
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/gms.sh"
. "$MODDIR/lib/speed.sh"

wifi_band() {
	freq=$(iw dev wlan0 link 2>/dev/null | sed -n 's/^[[:space:]]*freq: \([0-9]*\).*/\1/p')
	if [ -z "$freq" ]; then
		echo "not connected"
	elif [ "$freq" -lt 3000 ]; then
		echo "2.4 GHz"
	elif [ "$freq" -lt 5930 ]; then
		echo "5 GHz"
	else
		echo "6 GHz"
	fi
}

driver_name() {
	if [ "$(driver_version)" = "$ORIGINAL_DRIVER" ]; then
		echo original
	elif s24_driver_loaded; then
		echo "Galaxy S24"
	else
		echo unknown
	fi
}

# Off <-> on. The driver changes at the next restart, the Play services settings right away.
toggle() {
	if [ -e "$STATE/off" ]; then
		rm -f "$STATE/off" "$STATE/failures" "$STATE/pending"
		log "switched on by you"
		if [ "$(cat "$STATE/status" 2>/dev/null)" = on ]; then # off and on again without a restart
			gms_on && log "Play services settings put back"
			speed_sync
			echo "AirDrop is still ON."
		else
			echo "AirDrop will be ON after you restart the phone."
		fi
	else
		echo "$OFF_BY_USER" >"$STATE/off"
		log "$OFF_BY_USER"
		gms_off && echo "Play services settings: back to normal"
		speed_sync
		echo "AirDrop will be OFF after you restart the phone."
	fi
}

# Works without restarting the phone. During AirDrop the change waits until the link is closed.
toggle_speed() {
	if [ -e "$STATE/speed_off" ]; then
		rm -f "$STATE/speed_off"
		log "Faster AirDrop switched on by you"
	else
		echo "$OFF_BY_USER" >"$STATE/speed_off"
		log "Faster AirDrop $OFF_BY_USER"
	fi
	speed_sync
	return 0 # the page shows anything else as an error
}

speed_status() {
	if [ -e "$STATE/off" ]; then
		echo "off (AirDrop is off)"
	elif [ ! -d "$MOSEY_DATA/files" ]; then
		echo "waiting (Mosey has not started yet)"
	elif [ -e "$STATE/speed_pending" ] && ! airdrop_idle; then
		echo "waiting (changes when the AirDrop link closes)"
	elif [ -e "$STATE/speed_off" ]; then
		echo "off ($(cat "$STATE/speed_off"))"
	elif [ -e "$STATE/speed_why" ]; then
		echo "unavailable ($(cat "$STATE/speed_why"))"
	elif speed_ready; then
		echo on
	else
		echo "waiting (the settings are checked every 10 minutes)"
	fi
}

# usage: row <group> <name> <value> [value it needs]
row() {
	if [ -z "$4" ]; then
		match=
	elif [ "$3" = "$4" ]; then
		match=yes
	else
		match=no
	fi
	echo "$1|$2|${3:-not found}|$match|$4"
}

# Everything the module depends on, with the value found on this phone.
details() {
	chip=${PCI_POWER%/power}
	row "OnePlus system" Model "$(getprop ro.product.model)" "$NEED_MODEL"
	row "OnePlus system" "System build" "$(getprop ro.build.display.id)" "$NEED_BUILD"
	row "Kernel and drivers" Kernel "$(uname -r)" "$NEED_KERNEL"
	row "Kernel and drivers" "Wi-Fi chip" "$(cat "$chip/vendor" "$chip/device" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" "0x17cb 0x1107"
	row "Kernel and drivers" "cnss2 driver" "$(cat "$SYS/module/cnss2/scmversion" 2>/dev/null)" geb8ce2e76b6d
	row "Kernel and drivers" "mhi driver" "$(cat "$SYS/module/mhi/scmversion" 2>/dev/null)" g74207309ed0d
	row "Kernel and drivers" "Wi-Fi driver in use" "$(driver_name)"
	row "Google Play services" Version "$(app_info "$GMS" versionName)"
	if [ -e "$STATE/off" ]; then need=; else need=on; fi
	gms_values | while IFS="=" read -r name value; do
		row "Google Play services" "$name" "$value" $need
	done
	row "Google Mosey" Version "$(app_info "$MOSEY" versionCode)" "$SPEED_VERSION"
	if speed_wanted; then need=on; else need=; fi
	speed_values | while IFS="=" read -r name value; do
		row "Google Mosey" "$name" "$value" $need
	done
	row KernelSU Version "$("${KSUD:-/data/adb/ksud}" -V 2>/dev/null)"
}

case $1 in
status)
	echo "status=$(cat "$STATE/status" 2>/dev/null || echo 'waiting for a restart of the phone')"
	echo "next=$([ -e "$STATE/off" ] && echo off || echo on)"
	echo "failures=$(cat "$STATE/failures" 2>/dev/null || echo 0)"
	echo "wifi=$(wifi_band)"
	echo "mosey=$(pm path "$MOSEY" >/dev/null 2>&1 && echo installed || echo 'not active')"
	echo "link=$([ -e "$SYS/class/net/mosey0" ] && echo active || echo idle)"
	echo "speed=$(speed_status)"
	echo "speed_next=$([ -e "$STATE/speed_off" ] && echo off || echo on)"
	;;
details)
	details
	;;
log) tail -n 60 "$STATE/log.txt" 2>/dev/null || echo "No entries yet." ;;
toggle) toggle ;;
speed) toggle_speed ;;
restart)
	sync
	svc power reboot || reboot
	;;
esac
