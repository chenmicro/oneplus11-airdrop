#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the three kernel modules for the OnePlus 11 (CPH2449, 17.0.1.200) from public source,
# everything at fixed versions. Needs x86_64 Linux and about 12 GB of space.
#
# usage: build.sh fetch|build <work folder> <output folder>

set -euo pipefail
command=$1
mkdir -p "$2" "$3"
WORK=$(cd "$2" && pwd)
OUT=$(cd "$3" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
JOBS=${JOBS:-$(nproc)}

TOOLS=$WORK/tc
ONEPLUS=$WORK/mods # OnePlus's vendor modules, with the kernel inside
KERNEL=$ONEPLUS/kernel_platform/msm-kernel
SAMSUNG=$WORK/s24
S23=$WORK/s23
BUILD=$WORK/b
DRIVER=$BUILD/qcacld-3.0

ONEPLUS_GIT=https://github.com/OnePlusOSS
ONEPLUS_FOLDERS=(
	kernel_platform
	vendor/oplus
	vendor/qcom/opensource/wlan
	vendor/qcom/opensource/dataipa
	vendor/qcom/opensource/datarmnet
	vendor/qcom/opensource/datarmnet-ext
	vendor/qcom/opensource/display-drivers/oplus/common/trackpoint
)

# usage: get_git <folder> <url> <commit> [only these folders...]
get_git() {
	local folder=$1 url=$2 commit=$3
	shift 3
	[ -e "$folder/.fetched" ] && return 0
	mkdir -p "$folder"
	git -C "$folder" init -q
	git -C "$folder" remote add origin "$url" 2>/dev/null || true
	[ $# = 0 ] || git -C "$folder" sparse-checkout set "$@"
	git -C "$folder" fetch -q --depth 1 --filter=blob:none origin "$commit"
	git -C "$folder" checkout -q FETCH_HEAD
	[ "$(git -C "$folder" rev-parse HEAD)" = "$commit" ]
	touch "$folder/.fetched"
	echo "ok $url"
}

# The same for a submodule of this repo, at the commit the repo pins.
get_submodule() {
	local folder=$1 path=third_party/$2 url commit
	shift 2
	url=$(git -C "$REPO" config -f .gitmodules "submodule.$path.url")
	commit=$(git -C "$REPO" ls-files -s "$path" | cut -d' ' -f2)
	[ ${#commit} = 40 ]
	get_git "$folder" "$url" "$commit" "$@"
}

# usage: get_tool <name> <Android repository> <commit> [folder in it]
get_tool() {
	local folder=$TOOLS/$1 url=https://android.googlesource.com/$2/+archive/$3${4:+/$4}.tar.gz
	[ -e "$folder/.fetched" ] && return 0
	rm -rf "$folder"
	mkdir -p "$folder"
	curl -sSfL --retry 5 --retry-all-errors "$url" | tar xz -C "$folder"
	touch "$folder/.fetched"
	echo "ok $2"
}

fetch() {
	local jobs=()
	get_tool clang platform/prebuilts/clang/host/linux-x86 \
		425c8149f17c8d9914bf690b4d5abe45a13fb993 clang-r450784e &
	jobs+=($!)
	get_tool gcc platform/prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8 \
		f6d40532273c8bd628b960ecc0970c7294c8d891 &
	jobs+=($!)
	get_tool bt platform/prebuilts/build-tools 4649614b4030ad825f2e94401d04526651f44e88 &
	jobs+=($!)
	get_tool kbt kernel/prebuilts/build-tools e905be252a53d20c52bd9e59df3ff8fdd46b9eab &
	jobs+=($!)
	get_submodule "$SAMSUNG" SM-S928B-Kernel vendor/qcom/opensource/wlan &
	jobs+=($!)
	get_submodule "$S23" s23-ultra-tweaks src/wonder-patch &
	jobs+=($!)
	{
		get_git "$ONEPLUS" $ONEPLUS_GIT/android_kernel_modules_and_devicetree_oneplus_sm8550 \
			46a66233a2ce0cf4a9fc61e24ccd158cecfd711f "${ONEPLUS_FOLDERS[@]}"
		get_git "$KERNEL" $ONEPLUS_GIT/android_kernel_oneplus_sm8550 \
			8b939bbf6d3011c609584555ff690bd1f53af696
	} &
	jobs+=($!)
	for job in "${jobs[@]}"; do wait "$job"; done
}

set_up_tools() {
	local gcc=$TOOLS/gcc kbt=$TOOLS/kbt/linux-x86 bt=$TOOLS/bt
	mkdir -p "$WORK/hostbin" "$WORK/out"
	ln -sf "$bt/linux-x86/bin/gavinhoward-bc" "$WORK/hostbin/bc"
	export PATH=$TOOLS/clang/bin:$WORK/hostbin:$bt/path/linux-x86:$bt/linux-x86/bin:$kbt/bin:/usr/bin:/bin
	# the kernel must not pick up libraries of this computer: our compiler does not see them
	unset PKG_CONFIG_PATH
	export PKG_CONFIG_LIBDIR=$WORK/none
	export BISON_PKGDATADIR=$bt/common/bison M4=$bt/linux-x86/bin/m4

	local sysroot="--sysroot=$gcc/sysroot"
	if [ -d "$gcc/x86_64-linux" ]; then
		sysroot+=" --gcc-toolchain=$gcc"
	else
		local lib=$gcc/lib/gcc/x86_64-linux/4.8.3
		sysroot+=" -B$lib -L$lib -L$gcc/x86_64-linux/lib64"
	fi
	HOST_CFLAGS="$sysroot -I$kbt/include"
	HOST_LDFLAGS="$HOST_CFLAGS -L$kbt/lib64 -fuse-ld=lld --rtlib=compiler-rt -Wl,-rpath,$kbt/lib64"
}

# usage: kernel_make <log name> <make arguments...>
kernel_make() {
	local log=$WORK/$1.log
	shift
	if ! make -C "$KERNEL" O="$WORK/out" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= DEPMOD=depmod \
		DTC="$TOOLS/kbt/linux-x86/bin/dtc" HOSTCFLAGS="$HOST_CFLAGS" HOSTLDFLAGS="$HOST_LDFLAGS" \
		-j"$JOBS" "$@" >"$log" 2>&1; then
		grep -E "error:|undefined|ERROR|FATAL|can't open" "$log" | sort -u | head -30 || true
		tail -5 "$log"
		return 1
	fi
}

prepare_kernel() {
	cp "$HERE/config" "$WORK/out/.config"
	kernel_make prepare KCFLAGS="$COMMON" olddefconfig modules_prepare
	cp "$HERE/phone.symvers" "$WORK/out/Module.symvers" # checksums of the phone's own symbols
	echo "kernel prepared"
}

copy_sources() {
	rm -rf "$BUILD"
	mkdir -p "$BUILD/mhifix"
	cp -a "$SAMSUNG"/vendor/qcom/opensource/wlan/{qcacld-3.0,qca-wifi-host-cmn,fw-api,wonder} "$BUILD/"
	[ -e "$DRIVER/cmn" ] || ln -s ../qca-wifi-host-cmn "$DRIVER/cmn"
	cp "$HERE/op11_cnss_compat.h" "$DRIVER/core/pld/src/"
	python3 -I "$HERE/patch_driver.py" "$DRIVER"
	cp "$S23/src/wonder-patch/wonder_main.c" "$BUILD/wonder/main.c"
	cp "$S23/src/wonder-patch/wonder_mac80211.c" "$BUILD/wonder/mac80211.c"
	cp "$HERE/mhifix/mhifix.c" "$BUILD/mhifix/"
	echo "obj-m += mhifix.o" >"$BUILD/mhifix/Makefile"
}

build_driver() {
	local vendor=$ONEPLUS/vendor/qcom/opensource
	local options=(
		WLAN_ROOT="$DRIVER" WLAN_COMMON_ROOT=cmn WLAN_COMMON_INC="$DRIVER/cmn" WLAN_FW_API="$BUILD/fw-api"
		MODNAME=kiwi_v2 DEVNAME=kiwi_v2 CHIP_NAME=kiwi_v2 WLAN_CTRL_NAME=wlan BOARD_PLATFORM=kalama
		WLAN_PLATFORM_INC="$vendor/wlan/platform/inc"
		DATA_IPA_INC="$vendor/dataipa/drivers/platform/msm/include"
		CONFIG_QCA_CLD_WLAN_PROFILE=pineapple_gki_kiwi-v2 CONFIG_QCA_CLD_WLAN=m
		CONFIG_QCA_WIFI_ISOC=0 CONFIG_QCA_WIFI_2_0=1 QCA_WIFI_FTM_NL80211=y
		CONFIG_CNSS_OUT_OF_TREE=y CONFIG_CNSS2=m CONFIG_CNSS2_QMI=y CONFIG_CNSS_QMI_SVC=m
		CONFIG_CNSS_PLAT_IPC_QMI_SVC=m CONFIG_CNSS_GENL=m CONFIG_WCNSS_MEM_PRE_ALLOC=m
		CONFIG_CNSS_UTILS=m
	)
	local flags="$COMMON -Wno-error=declaration-after-statement -I$BUILD/wonder/include"
	flags+=" -include $DRIVER/core/pld/src/op11_cnss_compat.h"
	kernel_make driver M="$DRIVER" modules "${options[@]}" KCFLAGS="$flags"
	echo "driver built"
}

build_helpers() {
	# wonder needs one symbol that only our driver has
	grep qca_s23_wonder_priv "$DRIVER/Module.symvers" >"$WORK/hook.symvers"
	kernel_make mhifix M="$BUILD/mhifix" modules KCFLAGS="$COMMON"
	kernel_make wonder M="$BUILD/wonder" modules KCFLAGS="$COMMON -I$BUILD/wonder/include" \
		KBUILD_EXTRA_SYMBOLS="$WORK/hook.symvers"
	echo "wonder and mhifix built"
}

build() {
	# the second flag keeps the work folder's path out of messages; file names in the symbol table keep it
	COMMON="-D__ANDROID_COMMON_KERNEL__ -ffile-prefix-map=$WORK=."
	set_up_tools
	prepare_kernel
	copy_sources
	build_driver
	build_helpers
	llvm-strip --strip-debug -o "$OUT/kiwi_v2-s24.ko" "$DRIVER/kiwi_v2.ko"
	llvm-strip --strip-debug -o "$OUT/wonder-s24.ko" "$BUILD/wonder/wonder.ko"
	llvm-strip --strip-debug -o "$OUT/mhifix.ko" "$BUILD/mhifix/mhifix.ko"
	python3 "$HERE/check.py" "$HERE/phone.symvers" "$WORK/hook.symvers" "$OUT"/*.ko
	(cd "$OUT" && sha256sum ./*.ko)
}

case $command in
fetch | build) $command ;;
*)
	echo "usage: build.sh fetch|build <work folder> <output folder>" >&2
	exit 2
	;;
esac
