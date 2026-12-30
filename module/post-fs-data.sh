#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Before Android looks for apps: decide whether this boot gets AirDrop,
# and take OnePlus's own Mosey app off the list of switched-off apps.

# The manager's shell has other versions of grep and dmesg: use the phone's own shell.
[ -z "$ASH_STANDALONE" ] || exec env -u ASH_STANDALONE /system/bin/sh "$0" "$@"
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"
rm -rf "${STATE:?}/run"
rm -f "$STATE/go" "$STATE/status" "$STATE/crashed"

if [ -e "$STATE/off" ]; then
	set_status "off ($(cat "$STATE/off"))"
	exit 0
fi

# The last start never got to "good": the phone crashed or was restarted during it.
if [ -e "$STATE/pending" ]; then
	rm -f "$STATE/pending"
	failures=$(($(cat "$STATE/failures" 2>/dev/null || echo 0) + 1))
	echo $failures >"$STATE/failures"
	log "the last start did not finish (time $failures)"
	if [ $failures -ge 2 ]; then
		echo "it failed twice; switch it on to try again" >"$STATE/off"
		set_status "off ($(cat "$STATE/off"))"
	else
		set_status "skipped for this boot (the last start did not finish)"
	fi
	exit 0
fi

if ! phone_fits; then
	set_status "off ($WHY)"
	log "not started: $WHY"
	exit 0
fi

ready() {
	: >"$STATE/go"
	set_status "waiting for the phone to be unlocked"
	exit 0
}

# After a soft reboot the changed list is still in place.
grep -q " $APP_LIST " "$MOUNTS" && ready

ours=$STATE/app_v2.xml
grep -vF "<disable pkg=\"$MOSEY\" " "$APP_LIST" >"$ours"
removed=$(($(wc -l <"$APP_LIST") - $(wc -l <"$ours")))
if [ $removed = 1 ] && ! grep -q "$MOSEY" "$ours" && grep -q '</app>' "$ours"; then
	chmod 644 "$ours"
	chcon u:object_r:system_file:s0 "$ours"
	mount -o bind "$ours" "$APP_LIST" && ready
fi
set_status "off (OnePlus's app list could not be changed)"
log "app_v2.xml is not as expected"
