# SPDX-License-Identifier: GPL-2.0-only
# Swaps the running Wi-Fi driver and firmware for the Galaxy S24's. Needs common.sh.
# give_up: nothing of the original has been thrown away yet, so it can be put back.
# fail:    only a restart of the phone brings the original back.

DRIVER_FILE=${DRIVER_FILE:-/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko}
FW_DIR=${FW_DIR:-/vendor/firmware_mnt/image/kiwi}
REGDB_DIR=${REGDB_DIR:-/odm/etc/wifi/kiwi}
WIFI_INI=${WIFI_INI:-/vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini}
KMSG=${KMSG:-/dev/kmsg}
WAKE_LOCK=${WAKE_LOCK:-/sys/power/wake_lock}
WAKE_UNLOCK=${WAKE_UNLOCK:-/sys/power/wake_unlock}
COMPACT_MEMORY=${COMPACT_MEMORY:-/proc/sys/vm/compact_memory}
DROP_CACHES=${DROP_CACHES:-/proc/sys/vm/drop_caches}

# The kernel searches these before FW_DIR.
FW_SEARCH=${FW_SEARCH:-"/etc/firmware /odm/firmware /data/vendor/firmware/update /vendor/firmware
	/firmware/image /vendor/firmware_mnt/image/qca6490 /data/oplus/fw_update /mnt/vendor/persist/copy
	/data/misc/wifi/rus /mnt/vendor/persist /odm/etc/wifi"}

# Kernel messages of a Wi-Fi crash. Only the Wi-Fi driver's own, so other drivers cannot trigger it.
CRASH='mhi_process_sfr|cnss.*(FW asserts|Fatal error|RDDM)|Received firmware hang event|QDF BUG'

kernel_mark() {
	echo "$1" >"$KMSG"
}

# Kernel messages after the last line with $1; all of them if that line has scrolled away.
kernel_log_since() {
	dmesg | awk -v mark="$1" '
		index($0, mark) { n = 0; next }
		{ line[n++] = $0 }
		END { for (i = 0; i < n; i++) print line[i] }'
}

wifi_crashed() {
	kernel_log_since "$MARK" | grep -qE "$CRASH"
}

wifi_connected() {
	iw dev wlan0 link 2>/dev/null | grep -q Connected
}

wifi_enabled() {
	cmd wifi status 2>/dev/null | grep -q 'Wifi is enabled'
}

stay_awake() {
	echo oneplus11_airdrop >"$WAKE_LOCK"
}

allow_phone_sleep() {
	echo oneplus11_airdrop >"$WAKE_UNLOCK" 2>/dev/null
}

check_driver_files() {
	[ "$(driver_version)" = "$ORIGINAL_DRIVER" ] || give_up "the original Wi-Fi driver is not loaded"
	for dir in $FW_SEARCH; do
		for f in amss20.bin phy_ucode20.elf; do
			[ -e "$dir/kiwi/$f" ] && give_up "another $f in $dir"
		done
	done
}

# A copy of the driver's settings with the longest wait allowed (10 s) before the chip first sleeps.
# The S24 firmware once crashed when it slept before Wi-Fi had connected. See allow_chip_sleep.
make_wifi_ini() {
	sed 's/^gRuntimePMDelay=500$/gRuntimePMDelay=10000/' "$WIFI_INI" >"$STATE/wifi.ini"
	changed=$(diff -u "$WIFI_INI" "$STATE/wifi.ini" | grep -c '^[-+][^-+]')
	if [ "$changed" != 2 ] || ! grep -q '^gRuntimePMDelay=10000' "$STATE/wifi.ini" ||
		! grep -q '^gRuntimePM=2' "$STATE/wifi.ini"; then
		give_up "unexpected Wi-Fi settings file"
	fi
}

# Every Wi-Fi restart sets the wait back to 10 s. Set the normal 0.5 s again
# when Wi-Fi was connected at two checks in a row.
allow_chip_sleep() {
	[ "$(cat "$PCI_POWER/autosuspend_delay_ms" 2>/dev/null)" = 10000 ] || return 0
	if ! wifi_connected; then
		WAS_CONNECTED=
	elif [ -z "$WAS_CONNECTED" ]; then
		WAS_CONNECTED=1
	else
		echo 500 >"$PCI_POWER/autosuspend_delay_ms"
		WAS_CONNECTED=
	fi
}

# mhifix in report mode prints the sizes and states below. Anything unexpected: do not go on.
check_chip_memory() {
	insmod "$MODDIR/ko/mhifix.ko" mode=0 2>/dev/null # always "fails": it never stays loaded
	report=$STATE/memory.txt
	kernel_log_since "$MARK" | grep -E 'mhifix|OP11_MHIFIX' >"$report"
	image=$(sed -n 's/.*fbc=[^(]*(\([0-9]*\)B).*/\1/p' "$report" | head -1)
	regions=$(grep -c 'fw_mem\[[0-9]*\] .*type=1 ' "$report")
	region=$(sed -n 's/.*fw_mem\[[0-9]*\] size=\(0x[0-9a-f]*\) .*type=1 .*/\1/p' "$report" | head -1)
	region=$(printf '%d' "${region:-0}" 2>/dev/null || echo 0)
	grep -q 'OP11_MHIFIX_OK mode=report' "$report" &&
		grep -q 'pm_state=0x1 img_pre_alloc=1 ' "$report" &&
		[ "${image:-0}" -ge 5922880 ] && [ "${image:-0}" -lt 7500000 ] &&
		[ "$regions" = 1 ] && [ "$region" -ge 1048576 ] && [ "$region" -le 33554432 ]
	ok=$?
	rm -f "$report"
	return $ok
}

# usage: cover <our file> <system file> <SELinux type>     a bind mount; a restart removes it
cover() {
	chmod 644 "$1" && chcon "u:object_r:$3:s0" "$1" && mount -o bind "$1" "$2" &&
		[ "$(sha256sum <"$2")" = "$(sha256sum <"$1")" ]
}

cover_firmware() {
	cover "$MODDIR/fw/amss20.bin" "$FW_DIR/amss20.bin" firmware_file &&
		cover "$MODDIR/fw/phy_ucode20.elf" "$FW_DIR/phy_ucode20.elf" firmware_file &&
		cover "$MODDIR/fw/regdb.bin" "$REGDB_DIR/regdb.bin" vendor_configs_file &&
		cover "$STATE/wifi.ini" "$WIFI_INI" vendor_configs_file
}

restore_original_driver() {
	s24_driver_loaded && return # it still needs these files; the next full restart undoes them
	for f in "$FW_DIR/amss20.bin" "$FW_DIR/phy_ucode20.elf" "$REGDB_DIR/regdb.bin" "$WIFI_INI"; do
		grep -q " $f " "$MOUNTS" && umount "$f"
	done
	if [ -n "$UNLOADED" ]; then
		insmod "$DRIVER_FILE"
		sleep 3
		svc wifi enable
	fi
}

load_wonder() {
	for try in 1 2 3; do
		insmod "$MODDIR/ko/wonder-s24.ko" && return 0
		echo 1 >"$COMPACT_MEMORY" # it needs a large block of memory
		sleep 2
	done
	return 1
}

swap_driver() {
	MARK="ONEPLUS11_AIRDROP start $$"
	kernel_mark "$MARK"
	stay_awake

	svc wifi disable
	for i in $(seq 15); do
		cmd wifi status | grep -q disabled && break
		sleep 1
	done
	sleep 3
	if ! rmmod kiwi_v2; then
		svc wifi enable
		give_up "the original driver could not be unloaded"
	fi
	UNLOADED=1
	sleep 2
	check_chip_memory || give_up "unexpected state of the Wi-Fi chip's memory"
	cover_firmware || give_up "the firmware could not be put in place"
	sync
	echo 3 >"$DROP_CACHES"
	echo 1 >"$COMPACT_MEMORY"
	sleep 1

	# from here on only a restart brings the original driver back
	kernel_mark "ONEPLUS11_AIRDROP free"
	insmod "$MODDIR/ko/mhifix.ko" mode=1 2>/dev/null
	kernel_log_since "ONEPLUS11_AIRDROP free" | grep -q 'OP11_MHIFIX_OK mode=freed' ||
		fail "the memory helper did not finish"
	insmod "$MODDIR/ko/kiwi_v2-s24.ko" || fail "the Wi-Fi driver did not load"
	for i in $(seq 25); do
		[ -e "$SYS/class/net/wlan0" ] && break
		sleep 1
	done
	wifi_crashed && fail "Wi-Fi crash while starting"
	[ -e "$SYS/class/net/wlan0" ] || fail "no Wi-Fi after loading the driver"
	svc wifi enable
	load_wonder || fail "wonder did not load"
	for i in $(seq 30); do
		wifi_connected && break
		sleep 1
	done
	wifi_crashed && fail "Wi-Fi crash while connecting"
	log "driver and firmware loaded; Wi-Fi $(wifi_connected && echo connected || echo 'not connected yet')"
}
