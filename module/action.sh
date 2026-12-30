#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# The action button: the same as the switch on the module's page.

# The manager's shell has other versions of grep and dmesg: use the phone's own shell.
[ -z "$ASH_STANDALONE" ] || exec env -u ASH_STANDALONE /system/bin/sh "$0" "$@"
sh "${0%/*}/bin/ui.sh" toggle
