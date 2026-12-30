#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Runs at the restart after removing the module. That restart already brought back the original
# driver and firmware; only the Play services and Mosey settings are left, once the phone is unlocked.

# The manager's shell has other versions of grep and dmesg: use the phone's own shell.
[ -z "$ASH_STANDALONE" ] || exec env -u ASH_STANDALONE /system/bin/sh "$0" "$@"
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"
if [ ! -e "$STATE/flags" ] && [ ! -e "$STATE/speed.pb" ]; then
	rm -rf "$STATE"
	exit 0
fi

mkdir -p "$STATE/bin"
cp -R "$MODDIR/lib" "$STATE/"
cp "$MODDIR/bin/opflags" "$STATE/bin/"
chmod 700 "$STATE/bin/opflags"
cat >"$STATE/undo.sh" <<'END'
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/gms.sh"
. "$MODDIR/lib/speed.sh"
tries=0
until [ "$(getprop sys.user.0.ce_available)" = true ] && [ -f "$GMS_DB" ]; do
	tries=$((tries + 1))
	[ $tries -gt 8000 ] && exit
	sleep 10
done
sleep 30
gms_off && speed_undo && rm -rf "$STATE"
END
setsid nsenter -t 1 -m sh "$STATE/undo.sh" </dev/null >/dev/null 2>&1 &
