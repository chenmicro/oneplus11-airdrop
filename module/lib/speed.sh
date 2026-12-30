# SPDX-License-Identifier: GPL-2.0-only
# "Faster AirDrop": four settings of the Mosey app itself. Google built these features and left them
# off, so AirDrop sends at one fixed, slow speed. Needs common.sh and gms.sh.
# A problem in here only switches this feature off, never the module.

SPEED_VERSION=27391 # the Mosey version these settings were tested with
SPEED_SETTINGS="45767349 45768303 45768304 45768306"
# 45767349: Mosey sends its settings to its service at all (the others need it)
# 45768303: Mosey joins small packets into larger ones
# 45768304: the Wi-Fi chip bundles packets
# 45768306: the Wi-Fi chip chooses the speed

MOSEY_DATA=${MOSEY_DATA:-/data/data/$MOSEY}
SPEED_CONFIG="mosey_app_android#$MOSEY"
SPEED_PB=$MOSEY_DATA/files/phenotype/shared/$SPEED_CONFIG.pb

# Stopping Mosey during AirDrop leaves dead network entries in Android until the next restart.
airdrop_idle() {
	[ ! -e "$SYS/class/net/mosey0" ] && [ ! -e "$SYS/class/net/wondertap0" ]
}

speed_wanted() {
	[ ! -e "$STATE/off" ] && [ ! -e "$STATE/speed_off" ]
}

# Our version of Mosey's settings file: a label (Mosey ignores a file without one), two empty
# fields, then every setting with the value "on".
speed_content() {
	printf '\012\021oneplus11_airdrop\032\000\040\000'
	for name in $SPEED_SETTINGS; do
		printf '\052\014\012\010%s\030\001' "$name"
	done
}

# Copies of the settings that Play services keeps. Mosey prefers them to its own file.
speed_copies() {
	grep -rlaF "$SPEED_CONFIG" "$GMS_DATA/app_phenotype_shared" 2>/dev/null | grep '\.pb$'
}

speed_ready() {
	speed_content | cmp -s - "$SPEED_PB" && [ -z "$(speed_copies)" ]
}

hex() { od -An -v -tx1 | tr -d ' \n'; }

# Prints "setting=on|off" for each setting, as Mosey sees it.
speed_values() {
	content=
	[ -n "$(speed_copies)" ] || content=$(hex <"$SPEED_PB" 2>/dev/null)
	for name in $SPEED_SETTINGS; do
		case "$content" in
		*"$(printf '%s\030\001' "$name" | hex)"*) echo "$name=on" ;;
		*) echo "$name=off" ;;
		esac
	done
}

# On failure, WHY says what does not match.
speed_fits() {
	if [ ! -f "$SPEED_PB" ]; then
		WHY="Mosey has not run yet; open Quick Share once"
		return 1
	fi
	version=$(app_info "$MOSEY" versionCode)
	[ "$version" = $SPEED_VERSION ] && return 0
	WHY="made for Mosey version $SPEED_VERSION, this is ${version:-unknown}"
	return 1
}

speed_on() {
	if [ ! -e "$STATE/speed.pb" ]; then # keep the original
		if speed_content | cmp -s - "$SPEED_PB"; then
			printf '\012\000\032\000\040\000' >"$STATE/speed.pb"
		else
			cp "$SPEED_PB" "$STATE/speed.pb"
		fi || return 1
	fi
	speed_content >"$SPEED_PB"
	speed_copies | while read -r f; do
		mv -f "$f" "$f.opspeed"
	done
	am force-stop "$MOSEY" # it reads the settings when it starts
	speed_ready
}

speed_undo() {
	[ -e "$STATE/speed.pb" ] || return 0
	[ ! -f "$SPEED_PB" ] || cat "$STATE/speed.pb" >"$SPEED_PB" || return 1
	find "$GMS_DATA/app_phenotype_shared" -name '*.pb.opspeed' 2>/dev/null | while read -r f; do
		if [ -e "${f%.opspeed}" ]; then
			rm -f "$f" # Play services has made a new one since
		else
			mv "$f" "${f%.opspeed}"
		fi
	done
	am force-stop "$MOSEY"
	rm -f "$STATE/speed.pb"
}

# Brings the settings in line with the switch. Returns 0 if they already were, 1 if it changed
# something or could not. speed_pending asks the background script to try again soon.
speed_sync() {
	rm -f "$STATE/speed_pending"
	WHY=
	if speed_wanted && speed_fits; then
		if speed_ready; then
			rm -f "$STATE/speed_why"
			return 0
		fi
		if ! airdrop_idle; then
			: >"$STATE/speed_pending"
			return 1
		fi
		if speed_on; then
			rm -f "$STATE/speed_why"
			log "Faster AirDrop: settings put in place"
			return 1
		fi
		WHY="Mosey's settings could not be changed"
	fi
	if [ -e "$STATE/speed.pb" ]; then
		if ! airdrop_idle; then
			: >"$STATE/speed_pending"
			return 1
		fi
		speed_undo && log "Faster AirDrop: original settings put back"
	fi
	if [ -z "$WHY" ]; then
		rm -f "$STATE/speed_why"
	elif [ "$WHY" != "$(cat "$STATE/speed_why" 2>/dev/null)" ]; then
		echo "$WHY" >"$STATE/speed_why"
		log "Faster AirDrop not available: $WHY"
	fi
	[ -f "$SPEED_PB" ] || ! speed_wanted || : >"$STATE/speed_pending"
	return 1
}
