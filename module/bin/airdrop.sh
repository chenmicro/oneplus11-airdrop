# SPDX-License-Identifier: GPL-2.0-only
# Started by service.sh as root, in init's mount namespace. Waits for the first unlock, swaps the
# Wi-Fi driver and firmware, switches Mosey on, then watches over it.
# System files are only covered with bind mounts: every restart starts from the original ones.

MODDIR=${0%/*}/..
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/gms.sh"
. "$MODDIR/lib/speed.sh"
. "$MODDIR/lib/driver.sh"

CHECK_SECONDS=30

PERMISSIONS="BLUETOOTH_SCAN BLUETOOTH_ADVERTISE NEARBY_WIFI_DEVICES ACCESS_FINE_LOCATION
	ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION ACCESS_MEDIA_LOCATION ACCESS_LOCAL_NETWORK
	READ_MEDIA_VISUAL_USER_SELECTED"

report() {
	set_status "$*"
	log "$*"
}

give_up() {
	restore_original_driver
	rm -f "$STATE/pending"
	report "off for this boot ($1)"
	allow_phone_sleep
	exit
}

fail() {
	report "failed ($1); restarting the phone"
	am force-stop "$MOSEY"
	stop mosey_server
	kernel_log_since "$MARK" | tail -n 3000 >"$STATE/crash.txt"
	chmod 600 "$STATE/crash.txt"
	sync
	sleep 5
	reboot
	exit
}

phone_unlocked() {
	[ "$(getprop sys.boot_completed)" = 1 ] && [ "$(getprop sys.user.0.ce_available)" = true ]
}

wait_until_ready() {
	until phone_unlocked; do # app data is locked until the first unlock
		sleep 3
		[ -e "$STATE/off" ] && exit
	done
	sleep "${SETTLE_SECONDS:-20}"
	(cd "$MODDIR" && sha256sum -c SHA256SUMS >/dev/null 2>&1) ||
		give_up "a file of the module is damaged or missing"
	phone_fits || give_up "$WHY"
	s24_driver_loaded || check_driver_files
	pm path "$MOSEY" >/dev/null 2>&1 || give_up "Android did not accept the Mosey app"
	until wifi_enabled; do # switched off: wait for the user
		sleep 10
		[ -e "$STATE/off" ] && give_up "$OFF_BY_USER"
	done
	s24_driver_loaded || make_wifi_ini
}

# Android takes Mosey's permissions back a few minutes after starting.
# Gives back only the missing ones, and only from the list above.
grant_permissions() {
	missing=" $(dumpsys package "$MOSEY" | sed -n '/User 0:/,/User [1-9]/p' |
		sed -n 's/^ *android\.permission\.\([A-Z_]*\): granted=false.*/\1/p' | sort -u | tr '\n' ' ') "
	granted=0
	for name in $PERMISSIONS; do
		case "$missing" in
		*" $name "*)
			pm grant --user 0 "$MOSEY" "android.permission.$name" >/dev/null 2>&1
			granted=$((granted + 1))
			;;
		esac
	done
	[ $granted = 0 ] || log "gave Mosey $granted missing permissions"
}

apply_gms_settings() {
	if gms_on; then
		log "Play services settings put in place ($(gms_count) of 4)"
	else
		log "Play services: $WHY"
	fi
}

start_mosey() {
	grant_permissions
	speed_sync
	start mosey_server
	sleep 2
	service check "$MOSEY_SERVICE" | grep -q ': found' || log "Mosey's daemon did not register"
	pm enable --user 0 "$MOSEY/.ExternalSharingService" >/dev/null 2>&1
	if gms_ready; then
		am force-stop "$GMS" # it looks for Mosey when it starts
	else
		apply_gms_settings
	fi
}

on_crash() {
	: >"$STATE/crashed"
	if [ -e "$STATE/speed.pb" ] && speed_wanted; then # first try without the extra feature
		echo "switched off after a Wi-Fi crash" >"$STATE/speed_off"
		rm -f "$STATE/pending"
		fail "Wi-Fi crash; Faster AirDrop is now off"
	fi
	failures=$(($(cat "$STATE/failures" 2>/dev/null || echo 0) + 1))
	echo $failures >"$STATE/failures"
	[ $failures -lt 2 ] || echo "the Wi-Fi crashed twice; switch it on to try again" >"$STATE/off"
	rm -f "$STATE/pending" # counted here already
	fail "Wi-Fi crash number $failures while running"
}

# Sleeps until the kernel reports a Wi-Fi crash after MARK. on_crash runs inside the pipe,
# because the shell would otherwise wait for dmesg's next message first.
watch_for_crash() {
	until [ -e "$STATE/crashed" ]; do
		dmesg -w | grep --line-buffered -E "$CRASH|$MARK" | {
			seen=0
			while read -r line; do
				case "$line" in
				*"$MARK"*) seen=1 ;;
				*) [ $seen = 0 ] || {
					on_crash
					break
				} ;;
				esac
			done
		}
		# dmesg ended by itself: look once more, then follow it again from a new mark
		[ -e "$STATE/crashed" ] && break
		sleep 5
		wifi_crashed && on_crash
		MARK="ONEPLUS11_AIRDROP watch $(cut -d. -f1 /proc/uptime)"
		kernel_mark "$MARK"
	done
}

# Google can undo the settings. Not while switched off or during AirDrop.
gms_needs_repair() {
	[ ! -e "$STATE/off" ] && [ ! -e "$SYS/class/net/mosey0" ] && ! gms_ready
}

watch() {
	watch_for_crash &
	crash_watcher=$!
	checks=0
	next_repair=0
	repair_gap=120
	next_speed=0
	speed_gap=20
	while :; do
		sleep $CHECK_SECONDS
		checks=$((checks + 1))
		allow_chip_sleep
		# every 30 s for 10 minutes, then every 10 minutes
		if [ $checks -le 20 ] || [ $((checks % 20)) = 0 ]; then
			grant_permissions
		fi
		# every 30 minutes, with twice the pause after each repair
		if [ $((checks % 60)) = 0 ] && [ $checks -ge $next_repair ] && gms_needs_repair; then
			apply_gms_settings
			next_repair=$((checks + repair_gap))
			repair_gap=$((repair_gap * 2))
		fi
		# every 10 minutes, with twice the pause after each change; sooner if something waits
		if [ -e "$STATE/speed_pending" ] || { [ $((checks % 20)) = 0 ] && [ $checks -ge $next_speed ]; }; then
			if ! speed_sync && [ ! -e "$STATE/speed_pending" ]; then
				next_speed=$((checks + speed_gap))
				speed_gap=$((speed_gap * 2))
			fi
		fi
		if [ $checks = 6 ]; then
			rm -f "$STATE/pending"
			log "running for 3 minutes: start counted as good"
		fi
		[ $checks = 720 ] && rm -f "$STATE/failures" # 6 hours without a crash
		if [ -n "$TEST_CHECKS" ] && [ $checks -ge "$TEST_CHECKS" ]; then
			kill $crash_watcher
			exit
		fi
	done
}

[ -e "$STATE/go" ] || exit 0
# Android can run service.sh twice. mkdir works for only one of them, until the next start.
mkdir "$STATE/run" 2>/dev/null || exit 0
echo $$ >"$STATE/run/pid"
wait_until_ready
if s24_driver_loaded; then # only Android was restarted, the kernel kept running
	log "the Galaxy S24 driver is still loaded"
	MARK="ONEPLUS11_AIRDROP again $$"
	kernel_mark "$MARK"
else
	report "loading the Wi-Fi driver"
	: >"$STATE/pending" # still there at the next boot: this start did not end well
	sync
	swap_driver
fi
start_mosey
allow_phone_sleep
report "on"
watch
