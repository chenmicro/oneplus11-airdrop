# SPDX-License-Identifier: GPL-2.0-only
# The four Google Play services settings that let Quick Share hand shares to Mosey.
# They live in a database and in two files that Play services reads. Needs common.sh.

GMS_DATA=${GMS_DATA:-/data/data/$GMS}
GMS_DEVICE_DATA=${GMS_DEVICE_DATA:-/data/user_de/0/$GMS}
GMS_DB=$GMS_DATA/databases/phenotype.db
NEARBY_PB=$GMS_DATA/files/phenotype/shared/$GMS.nearby.pb
CORE_PB=$GMS_DEVICE_DATA/files/phenotype/shared/$GMS.pb
OPFLAGS=${OPFLAGS:-$MODDIR/bin/opflags}

# Files that root created next to the database must belong to Play services.
fix_db_owner() {
	for f in "$GMS_DB-wal" "$GMS_DB-shm" "$GMS_DB-journal"; do
		[ -e "$f" ] || continue
		chown "$(stat -c %u:%g "$GMS_DB")" "$f"
		chcon "$(stat -c %C "$GMS_DB")" "$f"
	done
}

# How many of the four settings are in the files Play services reads.
gms_count() {
	count=0
	for name in 45704091 45723015 sharing_package_whitelist_check_bypass; do
		grep -qaF "$name" "$NEARBY_PB" 2>/dev/null && count=$((count + 1))
	done
	grep -qaF sharing.TRANSFER_UPDATE "$CORE_PB" 2>/dev/null && count=$((count + 1))
	echo $count
}

# Prints "setting=on|off" for each of the four.
gms_values() {
	for name in 45704091 45723015 sharing_package_whitelist_check_bypass; do
		echo "$name=$(grep -qaF "$name" "$NEARBY_PB" 2>/dev/null && echo on || echo off)"
	done
	echo "45645310=$(grep -qaF sharing.TRANSFER_UPDATE "$CORE_PB" 2>/dev/null && echo on || echo off)"
}

# Play services also keeps newer copies of the same settings and prefers them.
# Lists the ones without our settings.
gms_newer_copies() {
	{
		grep -rlaF "$GMS.nearby " "$GMS_DATA/app_phenotype_shared" 2>/dev/null |
			while read -r f; do
				head -c 100 "$f" | grep -qaF "$GMS.nearby " && echo "$f"
			done
		grep -rlaF " $GMS " "$GMS_DEVICE_DATA/app_phenotype_shared" 2>/dev/null |
			while read -r f; do
				# the first name in the header is the package; small files hold no settings
				owner=$(head -c 100 "$f" | grep -aoE ' [A-Za-z0-9_.#]+ -?[0-9]+' | head -1 | cut -d' ' -f2)
				[ "$owner" = "$GMS" ] && [ "$(wc -c <"$f")" -gt 1024 ] && echo "$f"
			done
	} | grep '\.pb$' | while read -r f; do
		grep -qaE '45704091|nearby.sharing.TRANSFER_UPDATE' "$f" || echo "$f"
	done
}

gms_ready() {
	[ "$(gms_count)" = 4 ] && [ -z "$(gms_newer_copies)" ]
}

# Write a changed copy of a settings file back without touching its owner or label.
# usage: gms_edit <opflags command> <file>
gms_edit() {
	"$OPFLAGS" "$1" "$2" "$STATE/edit.new" && cat "$STATE/edit.new" >"$2"
	result=$?
	rm -f "$STATE/edit.new"
	return $result
}

gms_on() {
	if [ ! -f "$GMS_DB" ] || [ ! -f "$NEARBY_PB" ] || [ ! -f "$CORE_PB" ]; then
		WHY="Play services has no Quick Share settings yet; open Quick Share once"
		return 1
	fi
	: >"$STATE/flags" # remember that there is something to undo
	am force-stop "$GMS"
	if ! "$OPFLAGS" db-on "$GMS_DB" >"$STATE/db.txt" 2>&1; then
		fix_db_owner
		WHY="the Play services database could not be changed"
		return 1
	fi
	fix_db_owner
	am force-stop "$GMS"
	gms_edit pb-nearby "$NEARBY_PB" && gms_edit pb-core "$CORE_PB"
	edited=$?
	gms_newer_copies >"$STATE/copies.txt"
	while read -r f; do
		mv -f "$f" "$f.opoff"
	done <"$STATE/copies.txt"
	rm -f "$STATE/copies.txt"
	am force-stop "$GMS"
	[ $edited = 0 ] || WHY="the Play services settings files could not be changed"
	return $edited
}

# Takes out only what gms_on put in.
gms_off() {
	[ -e "$STATE/flags" ] || return 0
	[ -f "$GMS_DB" ] || return 1
	am force-stop "$GMS"
	"$OPFLAGS" db-off "$GMS_DB" >"$STATE/db.txt" 2>&1
	undone=$?
	fix_db_owner
	gms_edit pb-nearby-off "$NEARBY_PB"
	gms_edit pb-core-off "$CORE_PB"
	find "$GMS_DATA/app_phenotype_shared" "$GMS_DEVICE_DATA/app_phenotype_shared" \
		-name '*.pb.opoff' 2>/dev/null >"$STATE/copies.txt"
	while read -r f; do
		if [ -e "${f%.opoff}" ]; then
			rm -f "$f" # Play services has made a new one since
		else
			mv "$f" "${f%.opoff}"
		fi
	done <"$STATE/copies.txt"
	rm -f "$STATE/copies.txt"
	am force-stop "$GMS"
	[ $undone = 0 ] && rm -f "$STATE/flags"
	log "Play services settings taken out again: rc=$undone"
	return $undone
}
