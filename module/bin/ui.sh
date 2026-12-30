# SPDX-License-Identifier: GPL-2.0-only
# Commands for the module's page.   usage: ui.sh status|log|toggle|restart

MODDIR=${0%/*}/..
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/gms.sh"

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
			echo "AirDrop is still ON."
		else
			echo "AirDrop will be ON after you restart the phone."
		fi
	else
		echo "$OFF_BY_USER" >"$STATE/off"
		log "$OFF_BY_USER"
		gms_off && echo "Play services settings: back to normal"
		echo "AirDrop will be OFF after you restart the phone."
	fi
}

case $1 in
status)
	echo "status=$(cat "$STATE/status" 2>/dev/null || echo 'waiting for a restart of the phone')"
	echo "next=$([ -e "$STATE/off" ] && echo off || echo on)"
	echo "failures=$(cat "$STATE/failures" 2>/dev/null || echo 0)"
	echo "driver=$(driver_name)"
	echo "wifi=$(wifi_band)"
	echo "mosey=$(pm path "$MOSEY" >/dev/null 2>&1 && echo installed || echo 'not active')"
	echo "link=$([ -e "$SYS/class/net/mosey0" ] && echo active || echo idle)"
	echo "settings=$([ -f "$NEARBY_PB" ] && gms_count || echo locked)"
	;;
log) tail -n 60 "$STATE/log.txt" 2>/dev/null || echo "No entries yet." ;;
toggle) toggle ;;
restart)
	sync
	svc power reboot || reboot
	;;
esac
