# SPDX-License-Identifier: GPL-2.0-only
# Everything that depends on the root manager. Only KernelSU is supported so far;
# another manager, such as Magisk, gets its own branch in each function here.

MODULE_ID=oneplus11_airdrop

# Used by the installer. On failure, WHY says what is wrong.
manager_fits() {
	if [ "$BOOTMODE" != true ]; then
		WHY="install it from the KernelSU app, not from recovery"
	elif [ "$KSU" != true ] || [ "$APATCH" = true ]; then
		WHY="only KernelSU is supported so far"
	else
		return 0
	fi
	return 1
}

# KernelSU can also start after Android. Mosey's app is then already switched off for this boot.
started_with_the_phone() {
	[ "$KSU_LATE_LOAD" != 1 ]
}

# Shows the status under the module's name in the app, until the next boot.
show_on_card() {
	ksud=${KSUD:-/data/adb/ksud}
	[ -x "$ksud" ] || return 0
	KSU_MODULE=$MODULE_ID "$ksud" module config set --temp override.description \
		"Status: $1. Tap to open the page with the switches and the log." >/dev/null 2>&1
}
